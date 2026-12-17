<h1 align="center">
  <img src="docs/assets/meridian-wordmark.png" alt="Meridian" width="100%">
</h1>

<p align="center"><strong>Compare global indices, backtest strategies, and track paper trades on macOS.</strong></p>

<p align="center">
  <a href="README.md">简体中文</a> · <strong>English</strong> &nbsp;│&nbsp;
  <a href="#run-the-desktop-app">Quick start</a> · <a href="docs/guide.md">User guide (中文)</a> · <a href="docs/assets/meridian-logo.png">Logo</a>
</p>

Which market fell the furthest? Which recovered first? Meridian plots returns for up to six indices on one chart. Compare them on shared trading days, then inspect each market’s drawdown and see when it regained its previous peak.

In Strategy Lab, load the settings from a backtest into a paper trading account. As new data arrives, review each closing signal, any simulated trade at the next available open, and the resulting position. Meridian stores market data, reports, and daily ledgers locally in SQLite.

## Can one day change the outcome of a whole month?

![Cumulative Nasdaq-100 returns for April 2025. The lines diverge on April 9. Holding all month (blue) returned +1.52%. Missing that day (navy) returned −9.38%.](docs/assets/meridian-april.png)

The Nasdaq-100 rose **12.02%** on April 9, 2025. The blue line tracks the full month and ends up **1.52%**. The dark line sets just that day’s return to zero and ends the month down **9.38%**.

You can reproduce the experiment offline after cloning the repository. It uses only the Python 3 standard library.

```sh
git clone https://github.com/tedgamer-hub/meridian.git
cd meridian
python3 meridian_001.py 4
```

The [experiment](meridian_001.py) includes a sample of [Nasdaq-100 closing values from FRED](https://fred.stlouisfed.org/data/NASDAQ100). It sets each trading day’s return to zero in turn and compounds the remaining daily returns. Run it with `3` to compare March 2025. The script identifies the best and worst days in hindsight.

## Run the desktop app

You’ll need macOS 14 or later, an Xcode toolchain that supports Swift 5.9, and Python with SQLite 3.35 or later. The steps below use Python 3.13.

From the cloned `meridian` directory, run the following commands.

```sh
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install -r requirements.txt
./script/build_and_run.sh
```

On first launch, Meridian downloads market data. Click the update status in the lower-left corner to see progress by source. Press **⌘R** to refresh manually. You can browse downloaded data offline.

For subsequent launches, open `dist/一键更新 Meridian.app`. The build script records the paths to the project and the Python interpreter. Rebuild the app if you move the project or switch Python environments. To enable scheduled updates and macOS notifications, follow the [setup instructions in Chinese](docs/guide.md#后台与通知).

## Explore markets and test strategies

The app interface is in Chinese. The table below includes the labels you’ll see on screen.

| Research question | What to do in Meridian |
| --- | --- |
| How did different markets perform over the same period? | Choose two to six indices in **指数对比** (Compare indices). Each series starts at zero on the first shared trading day. The chart includes only dates when all selected markets traded. |
| How far did an index fall, and when did it recover? | Open **最大回撤** (Maximum drawdown) to find the peak, trough, and recovery date, if any. Switch to **K 线图** (Candlestick chart) to inspect the price action. |
| How does the moving average window affect results? | Press **⌘B** to open **策略实验室** (Strategy Lab). Run a backtest, then select **均线比较** (Compare moving averages) to compare several window lengths against a buy-and-hold benchmark. |
| What would the strategy do after the backtest? | Select **载入参数** (Load parameters) in the report and create a **前向模拟** (Paper trading) account. After each update, review new signals, positions, and simulated trades. |

Meridian covers the Nasdaq-100, S&P 500, Dow Jones Industrial Average, CSI 300, Hang Seng Index, and Nikkei 225. It uses daily prices from Sina Finance via AKShare for the CSI 300 and Yahoo Finance for the other five indices. Charts align markets by local trading date, so closing times can differ.

The four strategies are buy and hold, monthly investing from a fixed cash balance, a single moving average, and a moving average crossover. Backtests and paper trading use the [same simulation engine](meridian_005.py). It calculates signals after the close and simulates trades no earlier than the next available trading day’s open. You can set fees and slippage. The simulation excludes dividends, currency conversion, and taxes. Meridian has no brokerage connection.

## Back up and restore local data

**Git excludes the `data/` directory that Meridian creates at runtime.** Before moving to another Mac, pause scheduled updates, wait for any active update to finish, and back up the entire directory. Restore it to the project root before launching the app on the new Mac.

| Local file | Contents and recovery |
| --- | --- |
| `data/strategies.sqlite3` | Backtest reports, paper trading accounts, and daily ledgers. Downloading market data again cannot restore these records. |
| `data/meridian.sqlite3` | Market data. If you have all the original CSV files, run `python3 meridian_003.py` to rebuild this database offline. |
| `data/summary.csv` and source CSV files | Download status and historical prices. Run `python3 meridian_002.py` to fetch data again. Providers may revise prices or limit the available history. |

## Development and testing

The [SwiftUI app](Sources/MeridianUpdate/) reads the local market database. The [data collector](meridian_002.py) updates the CSV files, calls the [SQLite sync module](meridian_003.py), and then updates paper trading accounts. The [scheduler](meridian_background.py) and [notification helper](script/background/) can run while the main window is closed.

```sh
python3 -m unittest -v
swift test
```

The tests run offline. If the local market database is missing, Swift skips the test that queries historical daily prices.

See the [Meridian user guide (in Chinese)](docs/guide.md) for detailed instructions, metric formulas, differences between data sources, and troubleshooting.

---

[One day.](docs/assets/meridian-april.png) by [@tedgamer-hub](https://github.com/tedgamer-hub) and [@codex](https://github.com/codex).
