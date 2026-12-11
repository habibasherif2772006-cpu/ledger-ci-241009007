# Payment Ledger CI

A small bash project that turns raw payment transaction batches into a markdown audit report, plus a quality gate that checks the repo before the report is published. Every push and pull request against `main` runs the same checks and generates the same report in GitHub Actions.

Maintainer ID: `241009007`

## What it does

- `scripts/generate_ledger.sh` reads every `.csv` file in a directory of transaction batches and prints a markdown audit report: transaction count, approved volume, how many transactions were flagged or declined, how many were high value, and a per-category breakdown.
- `scripts/check_ledger.sh` is the quality gate. It checks the repo structure, shell script hygiene, accidental secrets, CSV schema, and then runs a functional test that compares generated output against a stored expected file. It exits non-zero if anything fails.
- `.github/workflows/ci.yml` runs the gate and then the report generator on GitHub, prints the report into the job summary, and uploads it as a build artifact.

## Repository layout

```
ledger-ci-241009007/
├── .github/
│   └── workflows/
│       └── ci.yml           # GitHub Actions pipeline
├── batches/
│   ├── batch1.csv           # transaction batch
│   └── batch2.csv           # transaction batch
├── scripts/
│   ├── check_ledger.sh      # quality gate, five phases
│   └── generate_ledger.sh   # audit report generator
└── tests/
    ├── expected_output.txt  # expected report for the sample batch
    └── sample_batches/
        └── sample.csv       # input used by the functional test
```

The repo also holds identical copies of three of those files at `scripts/scripts/check_ledger.sh`, `tests/scripts/generate_ledger.sh` and `batches/tests/sample_batches/sample.csv`. Nothing in the pipeline reads them.

## Batch file format

Each batch is a plain CSV with four columns and no header row:

```
TX1001,electronics,APPROVED,450
```

| Column | Meaning | Rules |
| --- | --- | --- |
| 1 | Transaction ID | must not be empty |
| 2 | Category | must not be empty, e.g. `electronics`, `travel`, `food`, `software` |
| 3 | Status | exactly one of `APPROVED`, `DECLINED`, `FLAGGED` |
| 4 | Amount | whole number, digits only, no currency symbol or decimals |

Blank lines are skipped. A row with more than four fields fails the gate. Every `.csv` file directly inside `batches/` is validated and included in the report.

## Running it locally

Needs bash 4 or newer (the report generator uses associative arrays).

```bash
chmod +x scripts/*.sh          # the scripts are stored without the executable bit
./scripts/check_ledger.sh      # quality gate
./scripts/generate_ledger.sh batches > REPORT.md
```

Run both from the repository root. They use paths relative to the working directory, so running them from somewhere else reports missing files.

`generate_ledger.sh` takes one optional argument, the directory to read CSVs from. It defaults to `batches`, so `./scripts/generate_ledger.sh` on its own reports on the shipped batches. Pass `tests/sample_batches` to reproduce the expected test output.

It exits 1 with one of these messages if it cannot read the directory:

```
ERROR: directory '<dir>' does not exist.
ERROR: no .csv files found in '<dir>'.
```

## What the report contains

The report is plain markdown printed to stdout. The script writes no files, so redirect it if you want one.

- `Maintainer ID`: hardcoded to `241009007` at the top of the script.
- `Total Transactions`: number of rows read across all batch files.
- `Approved Volume`: sum of the amounts of `APPROVED` rows.
- `Flagged or Declined`: number of rows whose status is `FLAGGED` or `DECLINED`.
- `High-Value Transactions (>850)`: number of rows whose amount is greater than 850.
- `Breakdown by Category`: one line per category, sorted alphabetically, with that category's transaction count, approved amount, and issue count. A category is marked `[REVIEW]` if it has at least one flagged or declined transaction, otherwise `[CLEAR]`.

Example, from `./scripts/generate_ledger.sh batches` with the two shipped batches (11 transactions):

```
# Payment Ledger Audit Report
-Maintainer ID: 241009007
-Total Transactions: 11
-Approved Volume: $4215
-Flagged or Declined: 4
-High-Value Transactions (>850): 4

## Breakdown by Category
-electronics: 3 transactions ($1500 approved, 1 issues) [REVIEW]
-food: 3 transactions ($205 approved, 1 issues) [REVIEW]
-software: 3 transactions ($1670 approved, 1 issues) [REVIEW]
-travel: 2 transactions ($840 approved, 1 issues) [REVIEW]
```

## The quality gate

`check_ledger.sh` runs five phases in order. Each check prints `[PASS]` or `[FAIL]`, and at the end the script prints either `RESULT: ALL CHECKS PASSED!` and exits 0, or `RESULT: N CHECK(S) FAILED!` and exits 1.

1. **Structure.** `batches/`, `scripts/` and `tests/sample_batches/` must be directories, and `tests/expected_output.txt` must exist.
2. **Script hygiene and syntax.** For each `scripts/*.sh`: the first line must be `#!/usr/bin/env bash` or `#!/bin/bash`, the file must be executable, and `bash -n` must pass. It also fails if no scripts are found at all.
3. **Secret scan.** Greps `batches/` and `scripts/` for `CARD_NUMBER=`, `CVV=` or `SECRET_KEY=` and fails if any appear. It excludes itself from the scan.
4. **CSV schema.** Every `batches/*.csv` must exist and be non-empty, and every row must have exactly four fields, a valid status, and a digits-only amount. All row problems are collected before the phase reports.
5. **Automated functional test.** Runs `./scripts/generate_ledger.sh tests/sample_batches` and diffs the output against `tests/expected_output.txt`. A difference fails the run and prints the diff.

Phase 2 is why the workflow runs `chmod +x scripts/*.sh` before the gate: the scripts are committed without the executable bit, so the gate would fail on a fresh checkout otherwise.

## How the CI pipeline works

`.github/workflows/ci.yml` defines a workflow named `Payment Ledger CI` with a single job, `ledger-ci-gate`, on `ubuntu-latest`.

It runs on:

- every push to `main`
- every pull request targeting `main`

The job checks out the repo and then runs three stages. Each step only runs if the previous one succeeded:

1. **Checkout repository.** `actions/checkout@v7`.
2. **Stage 1 - Run CI Quality Gate.** Makes `scripts/*.sh` executable and runs `./scripts/check_ledger.sh`. A failing check fails the job and stops the pipeline here.
3. **Stage 2 - Generate Payment Ledger Audit Report.** Runs `./scripts/generate_ledger.sh batches > REPORT.md`, prints the report to the log, and appends it to the job summary so it appears on the workflow run page.
4. **Stage 3 - Upload Report Artifact.** `actions/upload-artifact@v7` uploads `REPORT.md` as an artifact named `payment-ledger-report`.

To read the report from a run: open the Actions tab, pick the run, and download `payment-ledger-report` from the Artifacts section at the bottom of the run summary. The newest run on `main` is [48842107270](https://github.com/habibasherif2772006-cpu/ledger-ci-241009007/actions/runs/48842107270), and it passed.

## Notes and limits

- The maintainer ID (`241009007`) and the high-value threshold (`850`) are hardcoded at the top of `generate_ledger.sh`. Changing the threshold changes the report and would need `tests/expected_output.txt` updated to match.
- The report generator trusts its input. It counts any row with a non-empty first field, so malformed rows should be caught by `check_ledger.sh` before the report is generated, which is the order the CI job uses.
- The gate validates `batches/*.csv` only, at the top level of `batches/`. CSVs in subdirectories are not validated and not included in the report.
- The report goes to stdout only. In CI it is redirected to `REPORT.md` and uploaded; locally nothing is written unless you redirect it.
