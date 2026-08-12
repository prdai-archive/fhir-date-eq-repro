import ballerina/io;
import ballerinax/health.clients.fhir;
import ballerinax/health.fhir.r4;
import ballerinax/health.fhir.r4.international401;

// Reproduces the FHIR R4 date equality semantics check from the Azure FHIR
// notification: an eq search must match only when the query range fully
// contains the stored range, not when the ranges merely overlap.

type SearchCase record {|
    string queryValue;
    string[] expectedBirthDates;
|};

final string serverBase = "http://localhost:9090/fhir/r4";

public function main() returns error? {
    fhir:FHIRConnector fhirClient = check new ({baseURL: serverBase},
        enableCapabilityStatementValidation = false);

    string[] storedBirthDates = ["2000", "2000-03", "2000-03-13"];
    foreach string birthDate in storedBirthDates {
        international401:Patient patientBody = {
            birthDate: birthDate,
            name: [{family: "DateEqRepro", given: [birthDate]}]
        };
        fhir:FHIRResponse createResponse = check fhirClient->create(
            data = patientBody.toJson(), returnPreference = fhir:REPRESENTATION);
        json createdJson = <json>createResponse.'resource;
        json createdId = check createdJson.id;
        io:println(string `created Patient birthDate=${birthDate} id=${createdId.toString()}`);
    }

    // Expected results follow FHIR R4 eq semantics: the search range must
    // fully contain the stored range (http://hl7.org/fhir/R4/search.html#prefix).
    SearchCase[] searchCases = [
        {queryValue: "2000-03-13", expectedBirthDates: ["2000-03-13"]},
        {queryValue: "eq2000-03-13", expectedBirthDates: ["2000-03-13"]},
        {queryValue: "2000-03", expectedBirthDates: ["2000-03", "2000-03-13"]},
        {queryValue: "2000", expectedBirthDates: ["2000", "2000-03", "2000-03-13"]}
    ];

    boolean allPassed = true;
    foreach SearchCase searchCase in searchCases {
        fhir:FHIRResponse searchResponse = check fhirClient->search("Patient",
            searchParameters = <map<string[]>>{"birthdate": [searchCase.queryValue]});
        json bundleJson = <json>searchResponse.'resource;
        r4:Bundle resultBundle = check bundleJson.cloneWithType();
        string[] matchedBirthDates = [];
        foreach r4:BundleEntry bundleEntry in resultBundle.entry ?: [] {
            international401:Patient matchedPatient = check bundleEntry?.'resource.cloneWithType();
            matchedBirthDates.push(matchedPatient.birthDate ?: "(none)");
        }
        string[] sortedMatches = matchedBirthDates.sort();
        boolean casePassed = sortedMatches == searchCase.expectedBirthDates;
        allPassed = allPassed && casePassed;
        io:println(string `
GET /Patient?birthdate=${searchCase.queryValue}
  expected (R4 containment): ${searchCase.expectedBirthDates.toString()}
  actual:                    ${sortedMatches.toString()}
  ${casePassed ? "PASS" : "FAIL — overlap semantics suspected"}`);
    }

    io:println(allPassed
        ? "\nRESULT: server implements R4 date eq containment semantics"
        : "\nRESULT: server does NOT implement R4 date eq containment semantics");
}
