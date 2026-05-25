//+------------------------------------------------------------------+
//|                                                  JamesmariaEA.mq5 |
//|                                            Jamesmaria Etiuzale    |
//|                   Multi-pair EA: EURUSD, EURGBP, XAUUSD          |
//|                                                                    |
//|  Strategy (H1 entry + H4 confirmation):                                                         |
//|  - Entry TF: H1 (quality signals, 2-4 per day)
//|  - SL = 50% of equity (scales: $100 eq=$50 SL, $200 eq=$100 SL)
//|  - Gold: 0.01 lot per $100 equity | Forex: 0.10 lot per $100 equity                               |
//|  - Confirm TF: H4 (trade only with higher TF trend)                        |
//|  - Session filter: London + New York only                          |
//|  - Dynamic lot: 0.01 per $10 balance (scales with account)        |
//|  - Max 1 trade per symbol at a time                               |
//|  - Spread filter: skips entry if spread too wide (important!)     |
//+------------------------------------------------------------------+
#property copyright   "Jamesmaria Etiuzale"
#property version     "4.00"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\SymbolInfo.mqh>

CTrade         trade;
CPositionInfo  posInfo;
CSymbolInfo    symInfo;

//--- Input parameters
input group "=== SYMBOLS ==="
input bool     TradeEURUSD    = true;
input bool     TradeEURGBP    = true;
input bool     TradeXAUUSD    = true;

input group "=== LOT SIZING ==="
input double   LotPer100      = 0.10;    // Lot per $100 equity (EURUSD, EURGBP) — scales with balance
input double   GoldLotPer100  = 0.01;    // Lot per $100 equity (XAUUSD) — scales with balance
input double   SL_Pct         = 50.0;    // Stop Loss = X% of current equity (50 = risk half equity)
input double   MaxLot         = 5.0;     // Maximum lot size (safety cap)
input double   MinLot         = 0.01;    // Minimum lot size

input group "=== STRATEGY ==="
input int      FastEMA        = 21;      // Fast EMA period
input int      SlowEMA        = 50;      // Slow EMA period
input int      RSI_Period     = 14;      // RSI period
input double   RSI_OB         = 65.0;   // RSI overbought (sell zone)
input double   RSI_OS         = 35.0;   // RSI oversold (buy zone)
input int      ATR_Period     = 14;      // ATR period for SL/TP
input double   ATR_TP_Multi   = 2.5;    // TP = ATR x this multiplier (RR ~1:1.7)
input double   RiskReward     = 1.7;    // Risk:Reward ratio (TP = SL x this)
input int      MaxSpreadPts   = 30;      // Max allowed spread in points (skip if wider)

input group "=== SESSION FILTER (SERVER TIME) ==="
input int      LondonOpen     = 8;       // London session open hour (GMT)
input int      NYClose        = 21;      // New York session close hour (GMT)
input bool     UseSessionFilter = true;  // Enable session filter

input group "=== RISK MANAGEMENT ==="
input int      MagicNumber    = 20260524; // Unique EA identifier
input int      MaxTradesTotal = 3;        // Max open trades across all pairs
input double   DailyLossLimit = 5.0;     // Stop trading if daily loss > X% of balance
input bool     UseTrailingStop = true;    // Enable trailing stop
input double   TrailATRMulti  = 1.0;     // Trail stop distance in ATR multiples

//--- Global variables
datetime lastBarTime[];
string   symbols[];
int      symCount = 0;
double   dailyStartBalance = 0;
datetime lastDayChecked    = 0;

//+------------------------------------------------------------------+
//| Expert initialization                                             |
//+------------------------------------------------------------------+
int OnInit()
{
   //--- Build symbol list
   symCount = 0;
   string tempSyms[3];
   if(TradeEURUSD) tempSyms[symCount++] = "EURUSD";
   if(TradeEURGBP) tempSyms[symCount++] = "EURGBP";
   if(TradeXAUUSD) tempSyms[symCount++] = "XAUUSD";

   if(symCount == 0) {
      Alert("JamesmariaEA: No symbols selected! Enable at least one pair.");
      return INIT_FAILED;
   }

   ArrayResize(symbols,     symCount);
   ArrayResize(lastBarTime, symCount);

   for(int i = 0; i < symCount; i++) {
      symbols[i]     = tempSyms[i];
      lastBarTime[i] = 0;
      // Ensure symbol is available
      if(!SymbolSelect(symbols[i], true)) {
         Alert("JamesmariaEA: Cannot find symbol ", symbols[i], " — check broker symbol names.");
         return INIT_FAILED;
      }
   }

   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(20);   // Allow 2 pip slippage
   trade.SetTypeFilling(ORDER_FILLING_IOC);

   dailyStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   lastDayChecked    = TimeCurrent();

   Print("JamesmariaEA initialized. Trading: ", symCount, " symbols. Balance: $",
         DoubleToString(dailyStartBalance, 2));
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert tick function                                              |
//+------------------------------------------------------------------+
void OnTick()
{
   //--- Reset daily balance tracker at start of new day
   MqlDateTime now;
   TimeToStruct(TimeCurrent(), now);
   MqlDateTime last;
   TimeToStruct(lastDayChecked, last);
   if(now.day != last.day) {
      dailyStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
      lastDayChecked    = TimeCurrent();
      Print("JamesmariaEA: New day. Starting balance: $", DoubleToString(dailyStartBalance, 2));
   }

   //--- Daily loss limit check
   if(IsDailyLossBreached()) {
      Comment("JamesmariaEA: Daily loss limit reached. No new trades today.");
      return;
   }

   //--- Session filter
   if(UseSessionFilter && !IsSessionActive()) {
      Comment("JamesmariaEA: Outside trading session. Waiting...");
      return;
   }

   //--- Max total trades check
   if(CountAllOpenTrades() >= MaxTradesTotal) {
      Comment("JamesmariaEA: Max trades open (", MaxTradesTotal, "). Waiting for close.");
      ManageOpenTrades();
      return;
   }

   //--- Process each symbol
   for(int i = 0; i < symCount; i++) {
      ProcessSymbol(symbols[i], i);
   }

   ManageOpenTrades();
   UpdateComment();
}

//+------------------------------------------------------------------+
//| Process a single symbol                                           |
//+------------------------------------------------------------------+
void ProcessSymbol(string sym, int idx)
{
   //--- Only act on new bar (H1 timeframe — quality signals)
   datetime currentBar = iTime(sym, PERIOD_H1, 0);
   if(currentBar == lastBarTime[idx]) return;
   lastBarTime[idx] = currentBar;

   //--- Skip if already have a trade on this symbol
   if(HasOpenTrade(sym)) return;

   //--- Spread check — very important for live trading
   symInfo.Name(sym);
   symInfo.RefreshRates();
   double spread = symInfo.Spread();
   if(spread > MaxSpreadPts) {
      Print(sym, ": Spread too wide (", spread, " pts). Skipping.");
      return;
   }

   //--- Get indicator values (last closed bar = index 1)
   double ema_fast1 = GetEMA(sym, PERIOD_H1, FastEMA, 1);
   double ema_fast2 = GetEMA(sym, PERIOD_H1, FastEMA, 2);
   double ema_slow1 = GetEMA(sym, PERIOD_H1, SlowEMA, 1);
   double ema_slow2 = GetEMA(sym, PERIOD_H1, SlowEMA, 2);
   double rsi1      = GetRSI(sym, PERIOD_H1, RSI_Period, 1);
   double atr1      = GetATR(sym, PERIOD_H1, ATR_Period, 1);

   if(ema_fast1 == EMPTY_VALUE || ema_slow1 == EMPTY_VALUE ||
      rsi1 == EMPTY_VALUE || atr1 == EMPTY_VALUE) return;

   //--- Detect EMA crossover
   bool bullCross = (ema_fast2 <= ema_slow2) && (ema_fast1 > ema_slow1);
   bool bearCross = (ema_fast2 >= ema_slow2) && (ema_fast1 < ema_slow1);

   //--- Confirm with RSI
   bool buySignal  = bullCross && (rsi1 < RSI_OB) && (rsi1 > 40.0);
   bool sellSignal = bearCross && (rsi1 > RSI_OS) && (rsi1 < 60.0);


   //--- H4 trend confirmation (higher timeframe bias)
   double ema_h4_fast = GetEMA(sym, PERIOD_H4, FastEMA, 1);
   double ema_h4_slow = GetEMA(sym, PERIOD_H4, SlowEMA, 1);
   bool h4_bullish = (ema_h4_fast > ema_h4_slow);
   bool h4_bearish = (ema_h4_fast < ema_h4_slow);
   if(ema_h4_fast == EMPTY_VALUE || ema_h4_slow == EMPTY_VALUE) return;

   //--- Only trade WITH H4 trend
   if(buySignal  && !h4_bullish) buySignal  = false;
   if(sellSignal && !h4_bearish) sellSignal = false;

   //--- Gold extra filter: only trade with strong trend
   if(sym == "XAUUSD") {
      double ema200 = GetEMA(sym, PERIOD_H1, 200, 1);
      if(ema200 != EMPTY_VALUE) {
         double price = symInfo.Bid();
         if(buySignal  && price < ema200) buySignal  = false;  // Don't buy below 200 EMA
         if(sellSignal && price > ema200) sellSignal = false;  // Don't sell above 200 EMA
      }
   }

   //--- Calculate lot size dynamically
   double lot = CalcLotSize(sym);

   //--- SL in USD = equity * SL_Pct / 100
   //--- e.g. $100 equity = $50 SL | $200 equity = $100 SL
   double equity   = AccountInfoDouble(ACCOUNT_EQUITY);
   double sl_usd   = equity * (SL_Pct / 100.0);

   double ask      = symInfo.Ask();
   double bid      = symInfo.Bid();
   double point    = symInfo.Point();
   double tickSize = symInfo.TickSize();
   double tickVal  = symInfo.TickValue();

   //--- pip value in USD for this lot
   double pipValue = (tickVal / tickSize) * point * lot;
   if(pipValue <= 0) pipValue = lot * 10; // fallback

   //--- SL and TP distance in price
   double sl_dist = (sl_usd / pipValue) * point;
   double tp_dist = sl_dist * RiskReward;

   //--- Normalize to broker tick size
   sl_dist = MathRound(sl_dist / tickSize) * tickSize;
   tp_dist = MathRound(tp_dist / tickSize) * tickSize;

   //--- Broker minimum stop distance check
   int    minStops = (int)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   double minDist  = minStops * point;
   if(sl_dist < minDist) sl_dist = minDist * 1.5;
   if(tp_dist < minDist) tp_dist = minDist * 2.5;

   Print(sym, " | Equity: $", DoubleToString(equity,2),
         " | SL risk: $", DoubleToString(sl_usd,2),
         " | Lot: ", lot,
         " | SL: ", DoubleToString(sl_dist/point,1), " pips",
         " | TP: ", DoubleToString(tp_dist/point,1), " pips");

   //--- Open trade
   if(buySignal) {
      double sl = NormalizeDouble(ask - sl_dist, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS));
      double tp = NormalizeDouble(ask + tp_dist, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS));
      if(trade.Buy(lot, sym, ask, sl, tp, "JamesmariaEA-BUY-" + sym)) {
         Print("BUY opened: ", sym, " Lot:", lot, " SL:", sl, " TP:", tp,
               " ATR:", DoubleToString(atr1, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS)));
      } else {
         Print("BUY failed: ", sym, " Error:", trade.ResultRetcode(), " - ", trade.ResultRetcodeDescription());
      }
   }
   else if(sellSignal) {
      double sl = NormalizeDouble(bid + sl_dist, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS));
      double tp = NormalizeDouble(bid - tp_dist, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS));
      if(trade.Sell(lot, sym, bid, sl, tp, "JamesmariaEA-SELL-" + sym)) {
         Print("SELL opened: ", sym, " Lot:", lot, " SL:", sl, " TP:", tp,
               " ATR:", DoubleToString(atr1, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS)));
      } else {
         Print("SELL failed: ", sym, " Error:", trade.ResultRetcode(), " - ", trade.ResultRetcodeDescription());
      }
   }
}

//+------------------------------------------------------------------+
//| Manage open trades — trailing stop                                |
//+------------------------------------------------------------------+
void ManageOpenTrades()
{
   if(!UseTrailingStop) return;

   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Magic() != MagicNumber) continue;

      string sym    = posInfo.Symbol();
      double atr    = GetATR(sym, PERIOD_H1, ATR_Period, 1);
      if(atr == EMPTY_VALUE) continue;

      double trailDist = atr * TrailATRMulti;
      double tickSize  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
      trailDist = MathRound(trailDist / tickSize) * tickSize;

      int    digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      double bid    = SymbolInfoDouble(sym, SYMBOL_BID);
      double ask    = SymbolInfoDouble(sym, SYMBOL_ASK);
      double curSL  = posInfo.StopLoss();

      if(posInfo.PositionType() == POSITION_TYPE_BUY) {
         double newSL = NormalizeDouble(bid - trailDist, digits);
         if(newSL > curSL + tickSize) {
            trade.PositionModify(posInfo.Ticket(), newSL, posInfo.TakeProfit());
         }
      }
      else if(posInfo.PositionType() == POSITION_TYPE_SELL) {
         double newSL = NormalizeDouble(ask + trailDist, digits);
         if(curSL == 0 || newSL < curSL - tickSize) {
            trade.PositionModify(posInfo.Ticket(), newSL, posInfo.TakeProfit());
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Calculate dynamic lot size                                        |
//+------------------------------------------------------------------+
double CalcLotSize(string sym)
{
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);

   // Gold uses 0.01 per $100, all others use 0.10 per $100
   double lotRate = (sym == "XAUUSD") ? GoldLotPer100 : LotPer100;
   double rawLot  = MathFloor((balance / 100.0) * lotRate * 100) / 100.0;

   double minL = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double maxL = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);

   rawLot = MathMax(rawLot, minL);
   rawLot = MathMin(rawLot, MathMin(maxL, MaxLot));
   rawLot = MathFloor(rawLot / step) * step;
   return NormalizeDouble(rawLot, 2);
}

//+------------------------------------------------------------------+
//| Session filter: London open to NY close                          |
//+------------------------------------------------------------------+
bool IsSessionActive()
{
   MqlDateTime t;
   TimeToStruct(TimeGMT(), t);
   int h = t.hour;
   return (h >= LondonOpen && h < NYClose);
}

//+------------------------------------------------------------------+
//| Daily loss limit check                                           |
//+------------------------------------------------------------------+
bool IsDailyLossBreached()
{
   double balance  = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity   = AccountInfoDouble(ACCOUNT_EQUITY);
   double lossPct  = ((dailyStartBalance - equity) / dailyStartBalance) * 100.0;
   return (lossPct >= DailyLossLimit);
}

//+------------------------------------------------------------------+
//| Check if EA already has an open trade on this symbol             |
//+------------------------------------------------------------------+
bool HasOpenTrade(string sym)
{
   for(int i = 0; i < PositionsTotal(); i++) {
      if(posInfo.SelectByIndex(i)) {
         if(posInfo.Symbol() == sym && posInfo.Magic() == MagicNumber)
            return true;
      }
   }
   return false;
}

//+------------------------------------------------------------------+
//| Count all open trades by this EA                                 |
//+------------------------------------------------------------------+
int CountAllOpenTrades()
{
   int count = 0;
   for(int i = 0; i < PositionsTotal(); i++) {
      if(posInfo.SelectByIndex(i)) {
         if(posInfo.Magic() == MagicNumber) count++;
      }
   }
   return count;
}

//+------------------------------------------------------------------+
//| Get EMA value                                                    |
//+------------------------------------------------------------------+
double GetEMA(string sym, ENUM_TIMEFRAMES tf, int period, int shift)
{
   int handle = iMA(sym, tf, period, 0, MODE_EMA, PRICE_CLOSE);
   if(handle == INVALID_HANDLE) return EMPTY_VALUE;
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(handle, 0, shift, 1, buf) <= 0) return EMPTY_VALUE;
   IndicatorRelease(handle);
   return buf[0];
}

//+------------------------------------------------------------------+
//| Get RSI value                                                    |
//+------------------------------------------------------------------+
double GetRSI(string sym, ENUM_TIMEFRAMES tf, int period, int shift)
{
   int handle = iRSI(sym, tf, period, PRICE_CLOSE);
   if(handle == INVALID_HANDLE) return EMPTY_VALUE;
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(handle, 0, shift, 1, buf) <= 0) return EMPTY_VALUE;
   IndicatorRelease(handle);
   return buf[0];
}

//+------------------------------------------------------------------+
//| Get ATR value                                                    |
//+------------------------------------------------------------------+
double GetATR(string sym, ENUM_TIMEFRAMES tf, int period, int shift)
{
   int handle = iATR(sym, tf, period);
   if(handle == INVALID_HANDLE) return EMPTY_VALUE;
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(handle, 0, shift, 1, buf) <= 0) return EMPTY_VALUE;
   IndicatorRelease(handle);
   return buf[0];
}

//+------------------------------------------------------------------+
//| Display live info on chart                                       |
//+------------------------------------------------------------------+
void UpdateComment()
{
   double balance  = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity   = AccountInfoDouble(ACCOUNT_EQUITY);
   double profit   = AccountInfoDouble(ACCOUNT_PROFIT);
   double dailyPL  = equity - dailyStartBalance;
   int    trades   = CountAllOpenTrades();

   string session  = (UseSessionFilter && !IsSessionActive()) ? "CLOSED" : "ACTIVE";
   string lossWarn = IsDailyLossBreached() ? " *** DAILY LIMIT HIT ***" : "";

   Comment(
      "===== JamesmariaEA =====\n",
      "Balance:      $", DoubleToString(balance, 2), "\n",
      "Equity:       $", DoubleToString(equity, 2), "\n",
      "Open P/L:     $", DoubleToString(profit, 2), "\n",
      "Today's P/L:  $", DoubleToString(dailyPL, 2), "\n",
      "Open Trades:  ", trades, "/", MaxTradesTotal, "\n",
      "Session:      ", session, lossWarn, "\n",
      "========================"
   );
}

//+------------------------------------------------------------------+
//| Cleanup on deinit                                                |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   Comment("");
   Print("JamesmariaEA stopped. Reason code: ", reason);
}
