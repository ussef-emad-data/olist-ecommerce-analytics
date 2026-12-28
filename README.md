# Olist E-Commerce Analytics

End-to-end ETL and analytics on the Brazilian Olist marketplace dataset: an SSIS pipeline, a SQL Server star-schema warehouse and a four-page Power BI report. University Data Management final project, submitted by a team of six.

![Executive overview](screenshots/pbi_01_executive_overview.jpg)

## My role

I built the project end to end: the SQL Server warehouse, the SSIS package, the Power Query model, the DAX measures and the Power BI report pages.

## Key results

| Metric | Value |
|---|---|
| Gross sales (items + freight) | R$ 15.84M |
| Orders in dataset | 99,441 |
| On-time delivery | 93.23% |
| Average review | 4.09 / 5 |

- Late orders average 2.27 stars, against 4.29 for on-time orders.
- Sales peaked in November 2017, at about R$ 1.18M.
- Credit cards carry 78.3% of the amount paid.

## Architecture

7 CSV files + 1 Excel file → SSIS → SQL Server (staging, warehouse, reject and audit schemas) → Power BI (41 DAX measures)

## Report pages

![Detailed analysis](screenshots/pbi_02_detailed_analysis.jpg)
![Time and performance](screenshots/pbi_03_time_performance.jpg)

## Repository

- `sql/`: database, warehouse load and validation scripts
- `ssis/`: SSIS solution
- `powerbi/`: report file and measures reference
- `screenshots/`: report, model and pipeline images

## Run it

1. Download the dataset from [Kaggle](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce). The SSIS inputs were prepared copies with line breaks in review comments flattened.
2. Run the scripts in `sql/`.
3. Open the SSIS solution, update the file paths and SQL Server connection, then run the package.
4. Open the `.pbix`, set your SQL Server connection and refresh.

## Limitations

Gross sales are not profit: the dataset has no product cost. The link between late delivery and reviews is descriptive, not proof of cause.

## Data licence

Brazilian E-Commerce Public Dataset by Olist, CC BY-NC-SA 4.0. The `.pbix` contains data derived from it.

## Author

Ussef Emad Hamdy, Computer Science (Data Science), Helwan National University
