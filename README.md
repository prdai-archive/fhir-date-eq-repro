# FHIR date eq search repro

Minimal reproduction showing that the WSO2 FHIR server uses range *overlap*
semantics for date equality searches, where FHIR R4 requires the search range
to *fully contain* the stored range
(see http://hl7.org/fhir/R4/search.html#prefix, prefix `eq`).

With patients whose `birthDate` is `2000`, `2000-03`, and `2000-03-13`,
`GET /Patient?birthdate=2000-03-13` must return only the `2000-03-13` patient.
The server currently returns all three, because each stored date range
overlaps the queried day.

## Layout

- `docker-compose.yml` — PostgreSQL plus the FHIR server, built directly from
  https://github.com/prdai-archive/wso2-fhir-server
- `client/` — Ballerina client using the WSO2 healthcare SDK
  (`ballerinax/health.clients.fhir`, `ballerinax/health.fhir.r4`,
  `ballerinax/health.fhir.r4.international401`). It creates the three
  patients and runs the equality searches, printing expected vs actual.

## Run

Prerequisites: Docker, Ballerina 2201.13+.

```bash
docker compose up -d --build
curl -fsS http://localhost:9090/health/ready   # wait until this returns 200

cd client
bal run
```

Use a fresh stack per run (`docker compose down -v`) so earlier patients do
not skew the search results.

## Expected output

Each search prints the R4-correct match set next to what the server actually
returned. On the current server the day- and month-precision equality
searches FAIL (extra matches from broader stored dates); the year search
passes only because at that width overlap and containment coincide.

The affected code is `internal/store/search.go` (`buildDateExists`), which
emits `tstzrange(value_low, value_high, '[]') && tstzrange(low, high, '[]')`
for `eq` instead of a containment predicate.
