# CADTrack

A relational database system for construction material request, delivery, and inventory tracking at CAD Custom Builders, Dauin, Negros Oriental.

CE SPEC 412: Database Management Systems in Construction, Fellowship Baptist College.
Christine Jane C. Dunn, Hendrick L. Gonzales, Cathyrine F. Banas, Louie A. Sian, Jolu T. Arbis.

## What is here

| Path | What it is |
|---|---|
| `index.html` | The working prototype (single page; opens in any browser) |
| `sql/cadtrack.sql` | Complete database script: 10 tables in 3NF, constraints, 9 triggers, 1 stored procedure, 2 views, sample data |
| `sql/cadtrack_demo_tests.sql` | 19 test cases (valid and invalid inputs) |
| `sql/cadtrack_test_run.txt` | Output of the 19 tests on a clean MariaDB 10.11 server |
| `docs/erd.png`, `docs/dfd.png` | Entity-relationship diagram and context data flow diagram |

## Run the database

On MySQL 8.0+ or MariaDB 10.11+:

```
mysql -u root -p < sql/cadtrack.sql
mysql -u root -p --force -t cadtrack < sql/cadtrack_demo_tests.sql
```

Compare the output with `sql/cadtrack_test_run.txt`. Fourteen cases are expected to end in an error; that error is the rule working.

## Publish the prototype on GitHub Pages

1. Create a public repository named `cadtrack` and upload every file in this folder (keep the folder layout).
2. Open **Settings → Pages**.
3. Under **Build and deployment**, set **Source** to *Deploy from a branch*, choose branch `main` and folder `/ (root)`, then **Save**.
4. After a minute the prototype is live at `https://<your-github-username>.github.io/cadtrack/`.
5. Put that link and the repository link in the paper (Methodology, Mock-up Prototyping Framework) in place of the highlighted text.

The prototype keeps its demo data in the browser; **Reset demo data** in the sidebar restores the sample data.
