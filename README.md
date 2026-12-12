# CodeLocator

CodeLocator takes a bug report (an issue description, an error message or a
stack trace) and ranks the files of a Python repository by how likely they are
to need the fix. It runs from the command line, in a small web app, or from
Python.

![The web app comparing hybrid, semantic and keyword search on django](docs/images/app-compare.png)

This is the course project for CS 410 (Text Information Systems), Fall 2026, at
the University of Illinois Urbana-Champaign, by Ashwin Pazhoor (`pazhoor2`).
The full write-up is in [report/REPORT.md](report/REPORT.md)
([PDF](report/REPORT.pdf)).

## Contents

- [Why](#why)
- [How it works](#how-it-works)
- [Requirements](#requirements)
- [Installation](#installation)
- [Quick start](#quick-start)
- [Command-line usage](#command-line-usage)
- [Web app](#web-app)
- [Python API](#python-api)
- [Results](#results)
- [Reproducing the experiments](#reproducing-the-experiments)
- [Troubleshooting](#troubleshooting)
- [Repository layout](#repository-layout)
- [Use of AI tools](#use-of-ai-tools)

## Why

A large share of the time spent on a bug goes into finding where it lives. The
report describes what went wrong in the words of the person who hit it, and the
developer has to map that onto files they may never have opened.

Keyword search handles this well when the report names an identifier or a
file, and poorly when the report and the code use different words. Embedding
models can close part of that gap. CodeLocator implements both approaches and
a hybrid of the two, and compares them on 150 real GitHub issues to answer one
question: does fusing keyword and semantic rankings beat either one alone?

## How it works

```
bug report ──► keyword search (BM25) ──────────────┐
     │                                             ├──► rank fusion ──► ranked files
     └──────► semantic search (code embeddings) ───┘
```

1. **Chunk.** Each `.py` file is split into functions, methods, class headers
   and module-level code using Python's `ast` module.
2. **Score.** Every chunk is scored against the bug report by one of the
   methods below.
3. **Rank.** A file gets the score of its best chunk. With `--functions`, the
   functions themselves are ranked instead.

| Method | Name | What it does |
|---|---|---|
| Hybrid (default) | `hybrid` | Combines the keyword and semantic rankings with reciprocal rank fusion, so a file both methods rank well rises to the top. |
| Keyword | `bm25` | BM25 with a tokenizer that splits identifiers: `parseHttpDate`, `parse_http_date` and "parse the HTTP date" all match. Fast, and needs no model. |
| Semantic | `dense-coderank` | Cosine similarity between embeddings of the report and of each chunk, from [CodeRankEmbed](https://huggingface.co/nomic-ai/CodeRankEmbed), a code search model. |

The other registered methods (`dense-minilm`, `hybrid-minilm`, `hybrid-hints`,
`hybrid-hints-depth50`, `hints`, `bm25-sum3`, `dense-coderank-sum3`) are the
research variants evaluated in the report.

The index is saved in a `.codelocator/` folder inside the repository you
search, and it is updated incrementally: after an edit, only the changed files
are re-chunked and only new or changed functions are re-embedded. Everything
runs on your machine. No code or bug report is sent anywhere.

## Requirements

- **Python 3.11 or newer** and **git**. The tests pass on Python 3.11, 3.12 and
  3.13.
- **macOS or Linux.** CodeLocator was developed on an Apple-silicon Mac, and
  the tests also run on Linux in CI. Windows has not been tested.
- **Disk space:** about 1.5 GB for the virtual environment with every extra
  installed (most of it is PyTorch), plus about 520 MB for the CodeRankEmbed
  model, which is downloaded once.
- **Memory:** a hybrid search over django peaks at about 2 GB.
- **A GPU is optional.** Embedding uses Apple MPS or CUDA when available and
  the CPU otherwise, which is about three times slower.
- **No accounts or credentials.** The model and the evaluation dataset are
  public downloads from Hugging Face. You need an internet connection for the
  installation and the first model download; after that, searching works
  offline.

## Installation

1. Clone the repository:

   ```bash
   git clone https://github.com/ashwinpazhoor21/Code-Locator.git
   cd Code-Locator
   ```

2. Create and activate a virtual environment:

   ```bash
   python3 -m venv .venv
   source .venv/bin/activate
   ```

3. Install CodeLocator with the embedding models and the web app (about a
   minute on a fast connection):

   ```bash
   pip install -e ".[dense,app]"
   ```

4. Check that it worked:

   ```bash
   codelocator --help
   ```

The `codelocator` command is available whenever this virtual environment is
active, from any folder. In a new terminal, run
`source .venv/bin/activate` from the `Code-Locator` folder again first.

The install is split so that you only download what you use:

| Install | Adds | Needed for |
|---|---|---|
| `pip install -e .` | `numpy`, `bm25s`, `datasets` | Required. Keyword search (`bm25`) and the evaluation code. |
| `".[dense]"` | `sentence-transformers` (which brings PyTorch), `einops` | Hybrid and semantic search, which includes the default method. |
| `".[app]"` | `streamlit` | The web app. |
| `".[dev]"` | `pytest`, `streamlit` | Running the tests. |
| `".[figures]"` | `matplotlib` | Regenerating the report figures. |

To run the tests (optional, under a minute, no model needed):

```bash
pip install -e ".[dev]"
pytest
```

## Quick start

This example searches Django. Clone it next to CodeLocator, not inside it:

```bash
cd ..
git clone --depth 1 https://github.com/django/django.git
cd django
```

Build the index:

```bash
codelocator index
```

The first run downloads the CodeRankEmbed model (about 520 MB) and embeds
about 12,000 functions, which takes two to four minutes on an Apple-silicon
laptop. Later runs take a few seconds.

```
Preparing hybrid search: embedding new and changed functions (the first run on a large repo can take several minutes)...
Built index for /path/to/django in 1.2s: 928 files, 12,099 chunks
  done in 162.8s: 11,998 embedded, 0 reused
```

Search with a bug report:

```bash
codelocator search "Saving a model with a timezone-aware datetime raises TypeError" -k 5
```

```
CodeLocator · django · hybrid · 12,099 chunks

  #   Score  File                                      Best match                                      Lines
  1  0.0315  django/db/models/fields/__init__.py       DateTimeField.get_prep_value                    L1702-1720
  2  0.0311  django/db/backends/oracle/operations.py   DatabaseOperations.adapt_datetimefield_value    L580-603
  3  0.0308  django/db/backends/sqlite3/operations.py  DatabaseOperations.convert_datetimefield_value  L288-294
  4  0.0305  django/utils/timezone.py                  make_aware                                      L237-245
  5  0.0304  django/templatetags/tz.py                 datetimeobject                                  L12-13

  Why #1: matched "model", "timezone", "aware", "datetime", "error"

Show code for a result: codelocator show 1
```

The top result is the function that prepares datetimes before a model is
saved. Print its code:

```bash
codelocator show 1
```

```
django/db/models/fields/__init__.py  ·  DateTimeField.get_prep_value  ·  lines 1702-1720
Matched: model · timezone · aware · datetime · error

1702      def get_prep_value(self, value):
1703          value = super().get_prep_value(value)
1704          value = self.to_python(value)
1705          if value is not None and settings.USE_TZ and timezone.is_naive(value):
...
1719              value = timezone.make_aware(value, default_timezone)
1720          return value
```

Then open the web app on the same repository:

```bash
codelocator ui
```

Your numbers will differ slightly, because Django changes every day. The
output above is from a December 2026 checkout.

## Command-line usage

Run these from inside the repository you want to search, or add `--repo PATH`
(for `index` and `ui`, pass the path as an argument instead).

### Index a repository

```bash
codelocator index
```

This lists the Python files, splits them into chunks and embeds the functions
for the default method. Run it again after editing code. It only processes
what changed.

- Files come from the working tree, so uncommitted edits are searched. Files
  ignored by git, tests and vendored code are skipped.
- `codelocator index --include-tests` also indexes test files.
- `codelocator index --method bm25` builds the keyword index only, with no
  model download. It takes about a second on django.
- To skip more folders, add a `.codelocator.toml` file to the repository with a
  line such as `exclude = ["docs/*"]`.
- In a git repository, `.codelocator/` is added to `.git/info/exclude`, so
  `git status` stays clean and the project's `.gitignore` is not touched.

### Search with a bug report

```bash
codelocator search "Saving a model with a timezone-aware datetime raises TypeError"
```

Pass `-` to read the report from standard input, which is handy for a stack
trace:

```bash
python manage.py test 2>&1 | codelocator search -
```

| Option | Meaning |
|---|---|
| `-k N` | Number of results (default 10). |
| `--method NAME` | Retrieval method (default `hybrid`). `keyword` and `semantic` are accepted as short names for `bm25` and `dense-coderank`. |
| `--functions` | Rank functions and methods instead of files. |
| `--json` | Machine-readable output, including the terms each result matched. |
| `--include-tests` | Also rank test files (index them first with `codelocator index --include-tests`). |
| `--repo PATH` | Repository to search (default: the nearest indexed folder at or above the current one). |

If the folder has no index yet, `search` builds one first. If files changed
since the last `index`, the search still runs and prints a warning.

### Compare retrieval methods

Run the same report through each method:

```bash
codelocator search "Saving a model with a timezone-aware datetime raises TypeError" --method bm25
```

```bash
codelocator search "Saving a model with a timezone-aware datetime raises TypeError" --method dense-coderank
```

```bash
codelocator search "Saving a model with a timezone-aware datetime raises TypeError" --method hybrid
```

On this report, keyword search puts `django/utils/timezone.py` first and has
`fields/__init__.py` fourth, the semantic model has it third, and the hybrid
puts it first because both lists rank it high. The web app shows the three
rankings side by side (see [Web app](#web-app)).

To make keyword search the default, for example on a machine without the
embedding model, set an environment variable:

```bash
export CODELOCATOR_METHOD=bm25
```

### View source code

```bash
codelocator show 2
```

`show N` prints the best-matching function of result `N` from the last search
in that repository, with line numbers and the matched words highlighted.

## Web app

```bash
codelocator ui
```

This starts a local Streamlit app and opens it at http://localhost:8501. Run
it from the repository you indexed, or pass the path: `codelocator ui PATH`.
Use `--port 8502` to pick another port and `--headless` to skip opening a
browser. Stop it with Ctrl+C.

The sidebar has a **Mode** switch with two modes.

**Search a repo**

1. **Repository path** is filled in with the repository the app was started
   from. To search another one, type its path and click **Index repo**. This
   button builds the keyword index only; for a large repository, run
   `codelocator index` in a terminal first so the first hybrid search does not
   have to embed every function.
2. Type or paste a bug report in the main box and click **Find relevant
   code**. Each result opens to show its best-matching function, with the
   matched words highlighted.
3. **Method** picks the retrieval method and **Show top** the number of
   results.
4. Turn on **Compare methods** to rank the same report with hybrid, semantic
   and keyword search. The first table lists each method's top files side by
   side, and the second shows where every one of those files ranks under each
   method.

**Benchmark**

Benchmark mode replays an issue from the 150-issue evaluation set. It needs
local copies of the 12 benchmark repositories (about 1.7 GB, about 3 minutes).
From the `Code-Locator` folder, run once:

```bash
python scripts/verify_data.py
```

Then, in the app, switch **Mode** to **Benchmark**, pick an issue, and click
**Rank with each method**. Each method ranks the repository as it was just
before the real fix. The app shows where the file that the fix changed lands
under each method and highlights it in the tables. For example,
`django__django-12125` gives rank 1 for hybrid, 2 for semantic and 11 for
keyword search, the same ranks as in the report.

The first benchmark run on a repository embeds that snapshot, which takes a
few minutes for a large project such as django. Later runs reuse the saved
vectors.

A scripted walkthrough with screenshots of all three views is in
[docs/DEMO.md](docs/DEMO.md).

## Python API

```python
from codelocator import Locator

loc = Locator("path/to/django")   # loads the saved index, or builds one
report = "Saving a model with a timezone-aware datetime raises TypeError"

for r in loc.search(report, k=5):                  # ranked files, default method
    print(r.file, r.best_symbol, r.best_lines, round(r.score, 4))

for r in loc.search(report, k=5, method="bm25"):   # any method, by name
    print(r.file, r.best_symbol)

for r in loc.search_functions(report, k=5):        # functions instead of files
    print(r.file, r.best_symbol, r.best_lines)
```

Each result has the file path, the score, the best-matching function
(`best_symbol`) and its line range (`best_lines`). `loc.update()` refreshes
the index after files change.

## Results

Evaluated on 150 issues from
[SWE-bench Lite](https://huggingface.co/datasets/SWE-bench/SWE-bench_Lite),
real GitHub issues from 12 Python projects, each paired with the fix that
closed it. A method is right at k when the file the fix changed is in its top
k. All numbers are percentages.

![Acc@k for the five main methods](report/figures/acc_at_k.png)

| Method | Acc@1 | Acc@3 | Acc@5 | Acc@10 | MRR |
|---|---|---|---|---|---|
| Keyword (BM25) | 43.3 | 65.3 | 71.3 | 80.7 | 56.2 |
| Semantic, all-MiniLM-L6-v2 | 35.3 | 62.0 | 71.3 | 81.3 | 51.5 |
| Semantic, CodeRankEmbed | 51.3 | 72.7 | 78.7 | 87.3 | 64.0 |
| Hybrid, BM25 + MiniLM | 48.0 | 70.0 | 78.7 | 88.0 | 61.4 |
| Hybrid, BM25 + CodeRankEmbed | 50.7 | 76.0 | 82.0 | 90.0 | 65.0 |
| Hybrid + report hints | 49.3 | 76.7 | 84.0 | 89.3 | 64.5 |
| Report hints alone | 28.7 | 42.0 | 45.3 | 48.0 | 35.5 |

In short:

- The hybrid beats keyword search by 7 to 11 points at every cutoff, and that
  gain is statistically reliable.
- It does not clearly beat CodeRankEmbed on its own. The code embedding model
  already delivers most of the improvement.
- The gain over keyword search is not largest on reports that share few words
  with the code, which was the second half of the hypothesis.
- When ranking functions instead of files, the hybrid is the best method on
  every metric (140 issues):

| Method | Acc@1 | Acc@5 | Acc@10 | MRR |
|---|---|---|---|---|
| Keyword (BM25) | 25.0 | 45.7 | 55.7 | 35.7 |
| Semantic, CodeRankEmbed | 24.3 | 47.9 | 56.4 | 36.7 |
| Hybrid, BM25 + CodeRankEmbed | 29.3 | 50.7 | 57.9 | 42.0 |

The report covers the method, confidence intervals, breakdowns, ablations and
limitations. The supporting files are
[results/findings.md](results/findings.md) (a summary),
[results/tables.md](results/tables.md) (every table),
[results/functions.md](results/functions.md) (function level) and
[results/examples.md](results/examples.md) (worked examples).

## Reproducing the experiments

Run everything in this section from the `Code-Locator` folder with the
virtual environment active. The issue texts are downloaded from Hugging Face
on first use, with no account needed.

### Rebuild the tables and figures from the saved runs

The per-issue output of every run is committed in `results/runs/` and
`results/function-runs/`, so the tables and figures can be rebuilt in a few
seconds without running any retrieval:

```bash
python scripts/run_all.py --tables
```

This rewrites `results/tables.md`, `results/examples.md` and
`results/functions.md`. Afterwards `git status` should show no changes: the
files come out identical. To print the overall table in the terminal:

```bash
python scripts/report.py
```

To redraw the three report figures into `report/figures/`:

```bash
pip install -e ".[figures]"
python scripts/figures.py
```

### Re-run the retrieval

First fetch the 12 benchmark repositories. This makes bare clones under
`data/repos/` (about 1.7 GB, about 3 minutes) and checks that every file a fix
changed exists at the right commit:

```bash
python scripts/verify_data.py
```

It should end with `150 instances checked, 0 with missing gold files`.

To re-run one method, use `--fresh`, which discards the saved results for that
method. Without it, issues that already have a saved result are skipped, so an
interrupted run can be resumed. Add `--limit 5` for a quick check on the first
five issues.

```bash
python -m codelocator.evaluate --method bm25 --fresh
```

```bash
python -m codelocator.evaluate --method hybrid --fresh
```

To re-run everything from nothing, delete the saved runs and start the full
pipeline. It runs all ten methods and the function-level evaluation, then
rebuilds the tables:

```bash
rm -r results/runs results/function-runs
python scripts/run_all.py
```

On an Apple-silicon laptop, keyword search takes about 7 minutes for the 150
issues, and the full pipeline takes about 1 hour 45 minutes, most of it
embedding 147,000 distinct code chunks with CodeRankEmbed. The embeddings are
cached in `data/cache/embeddings/` (about 330 MB), so later runs are much
faster. Set `CODELOCATOR_DEVICE=cpu` to keep the models off the GPU.

Keyword results are deterministic. Embedding-based results can move slightly
with different hardware or library versions, because near-ties between files
can flip.

`subset.json` lists the 150 issues. It was drawn once with
`python scripts/make_subset.py --n 150` (seed 410, half of each project's
issues) and does not need to be rebuilt.

## Troubleshooting

**`codelocator: command not found`.** The virtual environment is not active.
Run `source .venv/bin/activate` from the `Code-Locator` folder.

**`ModuleNotFoundError: No module named 'sentence_transformers'`.** The
default hybrid method needs the embedding extra. From the `Code-Locator`
folder, run `pip install -e ".[dense]"`, or use keyword search with
`--method bm25`.

**`error: the web app needs Streamlit`.** From the `Code-Locator` folder,
run `pip install -e ".[app]"`.

**No index, or the wrong repository is searched.** `search` and `show` use the
nearest indexed folder at or above the current directory. Either `cd` into the
repository or pass `--repo PATH`. `search` builds a missing index on its own;
`show` needs a previous `search` in the same repository. If you see
`warning: N file(s) changed since the last index`, run `codelocator index`.

**The first run is slow.** It downloads the CodeRankEmbed model (about 520 MB)
and embeds every function in the repository once. After that, a hybrid search
takes about 10 seconds from the command line, most of it loading the model
(the web app keeps the model loaded, so repeat searches are faster). Keyword
search with `--method bm25` takes a second or two and needs no model.

**`Warning: You are sending unauthenticated requests to the HF Hub`.**
Harmless. No Hugging Face account or token is needed.

**`A new version of the following files was downloaded from
https://huggingface.co/nomic-ai/CodeRankEmbed ... Make sure to double-check
they do not contain any added malicious code`.** Expected on the first
download. CodeRankEmbed ships its own model code, and CodeLocator loads it
with `trust_remote_code=True`.

**`NOTE: Redirects are currently not supported in MacOs`.** A harmless message
that some PyTorch versions print on macOS. If you hit GPU (MPS) errors or run
out of memory on a Mac, run on the CPU instead:
`CODELOCATOR_DEVICE=cpu codelocator search "..."`.

**`Port 8501 is not available`.** Another app, often an earlier
`codelocator ui`, is using the port. Stop it with Ctrl+C in its terminal, or
choose another port: `codelocator ui --port 8502`.

**Streamlit asks for an email address.** This happens the first time Streamlit
runs on a machine. Press Enter to skip it.

**`no clone of ... in data/repos` in Benchmark mode.** Run
`python scripts/verify_data.py` from the `Code-Locator` folder.

## Repository layout

```
codelocator/        the Python package
  cli.py              the codelocator command: index, search, show, ui
  locator.py          Locator, the search engine behind the CLI, app and API
  index.py            saved, incrementally updated index in .codelocator/
  chunker.py          splits files into functions with ast
  tokenizer.py        tokenizer that splits code identifiers
  bm25.py             keyword retriever
  dense.py, cache.py  embedding retriever and its on-disk vector cache
  hybrid.py           reciprocal rank fusion
  query.py            hints pulled from bug reports (paths, tracebacks, names)
  functions.py        function-level ranking
  methods.py          registry of retrieval methods by name
  data.py             SWE-bench loading and reading repositories from git
  evaluate.py         runs a method over the evaluation set
  metrics.py          Acc@k, MRR, MAP
  webapp.py           the Streamlit app
app.py              entry point for `streamlit run app.py`
scripts/            evaluation, analysis and figure scripts
results/            saved runs and the tables generated from them
report/             the report and its figures
tests/              unit tests (pytest)
docs/               demo walkthrough, screenshots and project notes
subset.json         the 150 evaluation issues
```

The `docs/` folder also holds the planning notes written during the project:
[PLAN.md](docs/PLAN.md) (schedule and design decisions),
[PHASES.md](docs/PHASES.md) (what each phase added) and
[PRODUCT.md](docs/PRODUCT.md) (the original product design, including ideas
that were not built, such as a GitHub bot).

## Use of AI tools

I used Claude, an AI assistant made by Anthropic, for debugging, planning and
testing, and for parts of the implementation where I needed assistance.
