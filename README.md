<h1 align="center">
  <img src="docs/assets/meridian-wordmark.png" alt="Meridian" width="100%">
</h1>

<p align="center"><strong>在 Mac 上比较全球指数，回测策略，跟踪模拟交易。</strong></p>

<p align="center">
  <strong>简体中文</strong> · <a href="README.en.md">English</a> &nbsp;│&nbsp;
  <a href="#启动桌面应用">快速开始</a> · <a href="docs/guide.md">使用手册</a> · <a href="docs/assets/meridian-logo.png">Logo</a>
</p>

同一段时间里，哪个市场跌得最深？哪个最早回到前高？Meridian 把六个指数的收益曲线画在同一张图上，让你按共同交易日比较表现，再逐个查看回撤和恢复日期。

在「策略实验室」中，你可以把一组回测参数载入模拟账户。每次行情更新后，逐日核对收盘信号、下一次开盘的模拟成交和持仓变化。行情、报告与账本都保存在本机的 SQLite 数据库中。

## 一天能改变整个月的结果吗？

![纳斯达克 100 在 2025 年 4 月的累计收益。两条曲线在 4 月 9 日分开，蓝线全月持有，收于 +1.52%，深色线跳过当日涨幅，收于 −9.38%。](docs/assets/meridian-april.png)

2025 年 4 月 9 日，纳斯达克 100 单日上涨 **12.02%**。蓝线记录全月持有的结果，月底上涨 **1.52%**。深色线只把这一天的收益设为零，其余交易日保持原样，月底下跌 **9.38%**。

克隆仓库后，用 Python 3 即可离线复现实验，无需安装第三方包。

```sh
git clone https://github.com/tedgamer-hub/meridian.git
cd meridian
python3 meridian_001.py 4
```

[实验脚本](meridian_001.py) 内置了来自 [FRED 的纳斯达克 100 收盘点位](https://fred.stlouisfed.org/data/NASDAQ100)。它依次将每个交易日的收益设为零，再对其余交易日的收益做复利计算。把参数换成 `3` 可以对照同年 3 月。最好和最差的交易日都是事后选出的。

## 启动桌面应用

需要 macOS 14 或更高版本、支持 Swift 5.9 的 Xcode 工具链，以及带 SQLite 3.35 或更高版本的 Python。以下步骤使用 Python 3.13。

在克隆得到的项目目录中运行以下命令。

```sh
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install -r requirements.txt
./script/build_and_run.sh
```

首次启动会联网下载行情。点击左下角的更新状态可查看各来源的进度，之后按 **⌘R** 手动更新。已有行情可以离线查看。

下次可直接打开 `dist/一键更新 Meridian.app`。构建脚本会记录项目和 Python 解释器的路径，移动项目或更换环境后需要重新构建。定时更新和 macOS 通知可按[使用手册](docs/guide.md#后台与通知)单独启用。

## 从行情到模拟账户

| 想研究的问题 | 在 Meridian 中怎么做 |
| --- | --- |
| 哪些市场在同一段时间表现不同？ | 在「指数对比」勾选 2 至 6 个指数。曲线以首个共同交易日为起点，按共同日期对齐。 |
| 下跌有多深，多久才回到前高？ | 打开「最大回撤」查看高点、低点和恢复日期，切换到「K 线图」检查对应走势。 |
| 同一策略换个均线周期会怎样？ | 按 **⌘B** 打开「策略实验室」，运行回测后用「均线比较」对照买入持有与不同周期的均线策略。 |
| 历史回测之后，策略会怎么做？ | 在报告中选择「载入参数」，创建前向模拟账户。每次更新行情后，逐日检查新信号、仓位和成交。 |

覆盖纳斯达克 100、标普 500、道琼斯工业平均、沪深 300、恒生指数和日经 225。主要日线中，沪深 300 通过 AKShare 读取新浪财经，其余五个指数来自 Yahoo Finance。不同市场按当地交易日期对齐，收盘时刻可能不同。

策略支持买入持有、按月定投、单均线和双均线。回测与前向模拟共用[同一套计算逻辑](meridian_005.py)，收盘后计算信号，最早按下一条可用日线的开盘价模拟成交。模拟可设置手续费和滑点，未计分红、汇率和税费。程序不连接券商。

## 本地数据与恢复

**仓库不包含运行时生成的 `data/` 目录。** 换机前请停止更新并单独备份该目录，恢复时在首次启动应用前将它放回项目根目录。

| 本机文件 | 内容与恢复方式 |
| --- | --- |
| `data/strategies.sqlite3` | 保存回测报告、模拟账户和逐日账本。重新下载行情无法恢复这些记录。 |
| `data/meridian.sqlite3` | 行情库。已有完整 CSV 时，可用 `python3 meridian_003.py` 离线重建。 |
| `data/summary.csv` 和各来源的 CSV | 记录采集状态和历史行情。可用 `python3 meridian_002.py` 重新采集，数据源可能修订或限制历史范围。 |

## 开发与测试

[SwiftUI 应用](Sources/MeridianUpdate/) 读取本地行情库。[采集脚本](meridian_002.py) 更新 CSV 后调用 [SQLite 同步模块](meridian_003.py)，再推进模拟账户。[后台调度](meridian_background.py) 和[通知助手](script/background/) 可独立于主窗口运行。

```sh
python3 -m unittest -v
swift test
```

测试不需要在线下载行情。缺少本地行情库时，Swift 会跳过依赖真实日线的查询测试。

更多操作、指标公式、数据源差异和故障排查见 [Meridian 使用手册](docs/guide.md)。

---

[《One day.》](docs/assets/meridian-april.png) 由 [@tedgamer-hub](https://github.com/tedgamer-hub) 与 [@codex](https://github.com/codex) 共同制作。
