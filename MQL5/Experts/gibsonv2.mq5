#property strict
#property version   "1.00"

#include <Trade\Trade.mqh>

//--- Inputs
input ENUM_TIMEFRAMES BreakoutTF     = PERIOD_M15; // Higher TF for breakout detection
input int    LookbackBars            = 20;         // Bars on BreakoutTF for channel
input int    PendingOffsetPts        = 5000;       // Stop order distance from market (points)
input int    StopLossPts             = 5000;       // SL distance (points)
input int    TakeProfitPts           = 10000;      // TP distance (points)
input int    PendingExpiryBars       = 10;         // Cancel pending after N M1 bars (0 = never)
input double LotSize                 = 0.1;
input ulong  Magic                   = 123456;
input bool   UseStopOrders           = true;       // true = BuyStop/SellStop, false = market

CTrade trade;
ulong    gPendingTicket = 0;
datetime gPendingBar    = 0;
datetime gLastSignalBar = 0;

int OnInit()
{
   trade.SetExpertMagicNumber(Magic);
   Print("Breakout EA initialized on ", _Symbol, " TF=", EnumToString(BreakoutTF));
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   DeletePending();
}

void OnTick()
{
   //--- clean up pending reference if order vanished (filled or deleted)
   if(gPendingTicket != 0 && !OrderSelect(gPendingTicket))
   {
      gPendingTicket = 0;
      gPendingBar = 0;
   }

   //--- only act on a new M1 bar
   static datetime lastBar = 0;
   datetime t = iTime(_Symbol, _Period, 0);
   if(t == lastBar) return;
   lastBar = t;

   //--- expire pending
   if(gPendingTicket != 0 && PendingExpiryBars > 0)
   {
      int barsHeld = Bars(_Symbol, _Period, gPendingBar, t) - 1;
      if(barsHeld >= PendingExpiryBars)
      {
         Print("Pending expired after ", barsHeld, " bars");
         DeletePending();
      }
   }

   //--- no new entries if we already have a position or pending order
   if(HasPosition() || gPendingTicket != 0) return;

   //--- get breakout channel on higher TF (exclude current higher-TF bar)
   double hi = iHigh(_Symbol, BreakoutTF, iBarShift(_Symbol, BreakoutTF, 0, true) + 1);
   double lo = iLow(_Symbol, BreakoutTF,  iBarShift(_Symbol, BreakoutTF, 0, true) + 1);

   double highest = -DBL_MAX;
   double lowest  =  DBL_MAX;
   int startShift = iBarShift(_Symbol, BreakoutTF, 0, true) + 1; // first closed higher-TF bar
   for(int i = startShift; i < startShift + LookbackBars; i++)
   {
      double h = iHigh(_Symbol, BreakoutTF, i);
      double l = iLow(_Symbol, BreakoutTF,  i);
      if(h > highest) highest = h;
      if(l < lowest)  lowest  = l;
   }
   if(highest <= 0 || lowest <= 0) return;

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   bool bullBreakout = bid > highest;  // price above channel high
   bool bearBreakout = ask < lowest;   // price below channel low

   Print("M1 bar ", TimeToString(t),
         " bid=", DoubleToString(bid,_Digits),
         " ask=", DoubleToString(ask,_Digits),
         " chHigh=", DoubleToString(highest,_Digits),
         " chLow=", DoubleToString(lowest,_Digits),
         " bull=", bullBreakout,
         " bear=", bearBreakout);

   if(bullBreakout)
   {
      if(UseStopOrders) PlaceBuyStop();
      else              OpenMarket(ORDER_TYPE_BUY);
   }
   else if(bearBreakout)
   {
      if(UseStopOrders) PlaceSellStop();
      else              OpenMarket(ORDER_TYPE_SELL);
   }
}

bool HasPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionSelectByTicket(tk) &&
         PositionGetString(POSITION_SYMBOL) == _Symbol &&
         PositionGetInteger(POSITION_MAGIC) == (long)Magic)
         return true;
   }
   return false;
}

void DeletePending()
{
   if(gPendingTicket != 0 && OrderSelect(gPendingTicket))
   {
      trade.OrderDelete(gPendingTicket);
      Print("Pending order ", gPendingTicket, " deleted");
   }
   gPendingTicket = 0;
   gPendingBar = 0;
}

void PlaceBuyStop()
{
   double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK) + PendingOffsetPts * _Point;
   double sl    = price - StopLossPts   * _Point;
   double tp    = price + TakeProfitPts * _Point;
   price = NormalizeDouble(price, _Digits);
   sl    = NormalizeDouble(sl, _Digits);
   tp    = NormalizeDouble(tp, _Digits);
   double lot = NormalizeDouble(LotSize, 2);

   if(trade.BuyStop(lot, price, _Symbol, sl, tp, ORDER_TIME_GTC, 0, "breakout buy stop"))
   {
      gPendingTicket = trade.ResultOrder();
      gPendingBar = iTime(_Symbol, _Period, 0);
      Print("BUY STOP placed ticket=", gPendingTicket,
            " price=", price, " sl=", sl, " tp=", tp);
   }
   else
      Print("BUY STOP FAILED retcode=", trade.ResultRetcode(),
            " desc=", trade.ResultRetcodeDescription());
}

void PlaceSellStop()
{
   double price = SymbolInfoDouble(_Symbol, SYMBOL_BID) - PendingOffsetPts * _Point;
   double sl    = price + StopLossPts   * _Point;
   double tp    = price - TakeProfitPts * _Point;
   price = NormalizeDouble(price, _Digits);
   sl    = NormalizeDouble(sl, _Digits);
   tp    = NormalizeDouble(tp, _Digits);
   double lot = NormalizeDouble(LotSize, 2);

   if(trade.SellStop(lot, price, _Symbol, sl, tp, ORDER_TIME_GTC, 0, "breakout sell stop"))
   {
      gPendingTicket = trade.ResultOrder();
      gPendingBar = iTime(_Symbol, _Period, 0);
      Print("SELL STOP placed ticket=", gPendingTicket,
            " price=", price, " sl=", sl, " tp=", tp);
   }
   else
      Print("SELL STOP FAILED retcode=", trade.ResultRetcode(),
            " desc=", trade.ResultRetcodeDescription());
}

void OpenMarket(ENUM_ORDER_TYPE type)
{
   double price = (type == ORDER_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                                           : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double sl = (type == ORDER_TYPE_BUY) ? price - StopLossPts * _Point
                                        : price + StopLossPts * _Point;
   double tp = (type == ORDER_TYPE_BUY) ? price + TakeProfitPts * _Point
                                        : price - TakeProfitPts * _Point;
   sl = NormalizeDouble(sl, _Digits);
   tp = NormalizeDouble(tp, _Digits);
   double lot = NormalizeDouble(LotSize, 2);

   if(!trade.PositionOpen(_Symbol, type, lot, price, sl, tp, "breakout market"))
      Print("MARKET FAILED retcode=", trade.ResultRetcode(),
            " desc=", trade.ResultRetcodeDescription());
   else
      Print("MARKET OK");
}
