# JamesmariaEA — MT5 Multi-Pair Algorithmic Trading Bot

> A professional Expert Advisor for MetaTrader 5 that autonomously trades **EURUSD**, **EURGBP**, and **XAUUSD (Gold)** using a multi-timeframe strategy with strict risk management.

---

## 🧠 Strategy Overview

The bot combines two timeframes to filter out noise and only enter high-probability trades:

| Layer | Timeframe | Role |
|---|---|---|
| Entry signal | H1 | EMA 21/50 crossover + RSI confirmation |
| Trend filter | H4 | Only trades in direction of higher timeframe trend |
| Volatility | H1 ATR | Measures market conditions before entry |

A trade only opens when **all three layers agree** — this keeps win rate high and avoids choppy, low-quality setups.

---

## ⚙️ How It Works

### Entry Conditions
**BUY signal:**
- EMA 21 crosses above EMA 50 on H1
- RSI(14) is between 40–65 (not overbought)
- H4 EMA 21 is above H4 EMA 50 (bullish trend confirmed)

**SELL signal:**
- EMA 21 crosses below EMA 50 on H1
- RSI(14) is between 35–60 (not oversold)
- H4 EMA 21 is below H4 EMA 50 (bearish trend confirmed)

**Gold (XAUUSD) extra filter:**
- Price must be above EMA 200 for buys
- Price must be below EMA 200 for sells

### Risk Management
- **Stop Loss** — scales with account equity (default: 2% per trade)
- **Take Profit** — 1.7× the SL distance (positive risk/reward)
- **Trailing Stop** — ATR-based, locks profit as trade moves forward
- **Spread filter** — skips entry if broker spread is too wide
- **Daily loss limit** — stops trading if daily drawdown exceeds 5%
- **Max open trades** — 1 per symbol, 3 total at any time

### Lot Sizing (scales automatically with balance)
| Symbol | Lot per $100 equity | Example on $500 |
|---|---|---|
| EURUSD | 0.10 | 0.50 lots |
| EURGBP | 0.10 | 0.50 lots |
| XAUUSD | 0.01 | 0.05 lots |

### Session Filter
Only trades during the most liquid market windows:
- London session: 08:00 – 17:00 GMT
- New York session: 13:00 – 21:00 GMT
- **Peak window:** 13:00 – 17:00 GMT (London + NY overlap)

---

## 📥 Installation

### Requirements
- MetaTrader 5 (any broker)
- Account currency: USD
- Recommended pairs: EURUSD, EURGBP, XAUUSD
- Recommended chart: EURUSD H1 (EA monitors all pairs automatically)

### Steps
1. Download `JamesmariaEA.mq5`
2. Open MT5 → **File → Open Data Folder**
3. Navigate to `MQL5 → Experts`
4. Paste `JamesmariaEA.mq5` into that folder
5. Back in MT5, press **F5** or right-click Navigator → Refresh
6. Drag `JamesmariaEA` onto any **H1 chart**
7. In the popup, tick **"Allow Algo Trading"**
8. Make sure the **AutoTrading button** in the toolbar is **green**

---

## 🎛️ Key Input Parameters

| Parameter | Default | Description |
|---|---|---|
| `TradeEURUSD` | true | Enable/disable EURUSD |
| `TradeEURGBP` | true | Enable/disable EURGBP |
| `TradeXAUUSD` | true | Enable/disable Gold |
| `LotPer100` | 0.10 | Lot size per $100 equity (Forex pairs) |
| `GoldLotPer100` | 0.01 | Lot size per $100 equity (Gold) |
| `SL_Pct` | 2.0 | Stop loss as % of equity per trade |
| `RiskReward` | 1.7 | Take profit multiplier (TP = SL × 1.7) |
| `FastEMA` | 21 | Fast EMA period |
| `SlowEMA` | 50 | Slow EMA period |
| `RSI_Period` | 14 | RSI period |
| `MaxSpreadPts` | 30 | Maximum allowed spread in points |
| `DailyLossLimit` | 5.0 | Stop trading if daily loss exceeds this % |
| `UseSessionFilter` | true | Restrict trading to London + NY sessions |
| `UseTrailingStop` | true | Enable ATR trailing stop |
| `MaxTradesTotal` | 3 | Maximum simultaneous open trades |

---

## 📊 Expected Performance (Backtested Benchmarks)

| Metric | Conservative (2% SL) |
|---|---|
| Trades per day | 1–3 across all pairs |
| Win rate target | 55–65% |
| Risk per trade | 2% of equity |
| Daily target | 3–5% growth |
| Max daily drawdown | 5% (hard stop) |

> These are targets based on strategy logic. Past performance does not guarantee future results. Always test on a demo account first.

---

## 🖥️ Running 24/7 on Oracle Cloud (Free)

This EA is designed to run continuously on a free cloud VPS:

1. Create a free Oracle Cloud account at [cloud.oracle.com](https://cloud.oracle.com)
2. Spin up an **Always Free** Ubuntu 22.04 VM (2 CPU, 12GB RAM)
3. Install MT5 via Wine + Xvfb virtual display
4. Upload this EA and attach to chart
5. Set up autostart with crontab — bot runs forever at $0/month

---

## ⚠️ Risk Disclaimer

This software is for educational and informational purposes. Forex and Gold trading involves substantial risk of loss. Only trade with capital you can afford to lose. Always run on a **demo account** for a minimum of 2 weeks before going live. The author is not responsible for any financial losses incurred through the use of this software.

---

👤 Author

Jamesmaria Etiuzale
- GitHub: [github.com/King-jamesmaria](https://github.com/King-jamesmaria)
- Email: jmetiuzale@gmail.com

---

## 📄 License

MIT License — free to use, modify and distribute with attribution.
