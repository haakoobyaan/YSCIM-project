# YSCIM: Smart City Infrastructure Management

A PostgreSQL database for running a city's infrastructure: the units and sensors spread across the city, the readings they send, incidents and the emergency units that respond to them, outages, maintenance requests, and the utility bills residents pay.

![PostgreSQL](https://img.shields.io/badge/PostgreSQL-4169E1?style=flat-square&logo=postgresql&logoColor=white)
![PL/pgSQL](https://img.shields.io/badge/PL%2FpgSQL-336791?style=flat-square&logo=postgresql&logoColor=white)
![Python](https://img.shields.io/badge/Python-3776AB?style=flat-square&logo=python&logoColor=white)
![Jupyter](https://img.shields.io/badge/Jupyter-F37626?style=flat-square&logo=jupyter&logoColor=white)

## Database design

![ER diagram](1.ERD.png)

The schema has 15 tables, grouped around a few main ideas:

- **People and places:** `Users`, `Role`, `Location`
- **Infrastructure and monitoring:** `InfrastructureUnit`, `Sensor`, `SensorData`
- **Incidents and response:** `Incident`, `EmergencyUnit`
- **Maintenance:** `MaintenanceRequest`, `MaintenanceHistory`, `InfrUnit_MaintRequest_Incident`
- **Outages:** `Outage`, `LocationOutage`
- **Utilities and billing:** `UtilityType` (electricity, water, gas, internet, heating), `Bill`

## What's inside

| File | What it does |
|------|--------------|
| `1.ERD.png`, `2.ERD.xml` | The ER diagram, as an image and as an editable draw.io file |
| `3.DDL.sql` | Creates all tables, keys and constraints |
| `4.DATA_GENERATION.ipynb` | Python notebook that generates realistic test data into `data/` |
| `data/` | The generated CSV files |
| `5.DML_README.md` | How to load the CSV files with `psql` |
| `6.DML.sql` | The `\copy` commands that load the data |
| `7.DQL.sql` | Analytical queries, joins and subqueries |
| `8.FUNCTIONS_AND_ADVANCED_OPERATIONS.sql` | Functions and triggers |
| `Query Specifications.pdf` | The requirements the queries were written against |

## Highlights

**Analytics** (`7.DQL.sql`)
- Which infrastructure units have the most incidents, by district
- How fast each emergency unit resolves incidents
- Utility revenue tracking
- Sensors that report abnormal readings most often

**Automation** (`8.FUNCTIONS_AND_ADVANCED_OPERATIONS.sql`)
- A new incident is automatically matched to the closest suitable emergency unit
- Unpaid bills are marked overdue by a trigger
- Users are notified when an outage reaches their location and again when it is resolved
- Helpers for infrastructure assessment, bill summaries per user, and adding sensor data or outages together with their locations

## How to run it

1. Create an empty PostgreSQL database.
2. Run `3.DDL.sql` to create the tables.
3. Load the data by following `5.DML_README.md` (it uses `psql` and `6.DML.sql`).
4. Run `8.FUNCTIONS_AND_ADVANCED_OPERATIONS.sql` to add the functions and triggers.
5. Try the queries in `7.DQL.sql`.

To regenerate the data, run `4.DATA_GENERATION.ipynb` in Jupyter.

## Team

- Milena Mkrtumyan ([@MilenaMkrtumyan](https://github.com/MilenaMkrtumyan))
- [@haakoobyaan](https://github.com/haakoobyaan)
- Lyudmila Zakaryan
