//+------------------------------------------------------------------+
//| MejaRisetLot.mq5                                                 |
//| Kalkulator lot di chart MT5 untuk pemakaian pribadi.             |
//| Tarik garis SL dan TP; lot dihitung dari risiko. Order hanya     |
//| dikirim setelah tombol ditekan dan dikonfirmasi.                 |
//+------------------------------------------------------------------+
#property copyright   "Meja Riset (pribadi)"
#property version     "1.00"
#property description "Tarik garis SL dan TP di chart. Lot dihitung dari risiko % equity,"
#property description "termasuk spread dan cadangan slippage. Tombol BUY/SELL meminta konfirmasi."

#include <Trade\Trade.mqh>

input double InpRiskPercent = 1.0;    // Risiko per posisi (% equity)
input double InpRiskMoney   = 0.0;    // Risiko nominal (isi > 0 untuk mengganti %)
input int    InpSlipPoints  = 0;      // Cadangan slippage SL (point), naikkan saat news
input int    InpDefaultSL   = 1000;   // Jarak SL awal (point). XAUUSD 2 digit: 1000 = $10
input double InpRR          = 2.0;    // TP awal = jarak SL x angka ini
input bool   InpConfirm     = true;   // Minta konfirmasi sebelum kirim order
input ulong  InpMagic       = 26120;  // Magic number
input int    InpX           = 12;     // Posisi panel dari kiri (pixel)
input int    InpY           = 28;     // Posisi panel dari atas (pixel)

CTrade trade;
const string P   = "MR_";
const string NSL = "MR_SL";
const string NTP = "MR_TP";
const int    NLINES = 8;

int    gDir  = 0;      // 1 = buy, -1 = sell, 0 = tidak valid
double gLots = 0;
double gSL   = 0;
double gTP   = 0;
double gRisk = 0;
bool   gTpOk = false;
uint   gLastCalc = 0;

//+------------------------------------------------------------------+
int VolDigits(double step)
  {
   int d = 0;
   double s = step;
   while(d < 8 && MathAbs(s - MathRound(s)) > 1e-8)
     {
      s *= 10.0;
      d++;
     }
   return d;
  }

double NormPrice(double p)
  {
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick > 0)
      p = MathRound(p / tick) * tick;
   return NormalizeDouble(p, _Digits);
  }

string Money(double v)
  {
   return DoubleToString(v, 2) + " " + AccountInfoString(ACCOUNT_CURRENCY);
  }

//+------------------------------------------------------------------+
void MakeLabel(string name, int x, int y, int size, color clr)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetString(0, name, OBJPROP_FONT, "Segoe UI");
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetString(0, name, OBJPROP_TEXT, " ");
  }

void MakeButton(string name, string text, int x, int y, int w, int h, color bg, color fg)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_COLOR, fg);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
   ObjectSetString(0, name, OBJPROP_FONT, "Segoe UI Semibold");
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
  }

void MakeLine(string name, double price, color clr, string text)
  {
   if(ObjectFind(0, name) < 0)
     {
      ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);
      ObjectSetInteger(0, name, OBJPROP_SELECTED, true);
     }
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
  }

void SetLine(int i, string text, color clr = clrWhite)
  {
   string n = P + "L" + IntegerToString(i);
   ObjectSetString(0, n, OBJPROP_TEXT, text == "" ? " " : text);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
  }

//+------------------------------------------------------------------+
void PlaceDefaultLines(int dir)
  {
   MqlTick t;
   if(!SymbolInfoTick(_Symbol, t))
      return;
   double d = InpDefaultSL * _Point;
   double sl = dir > 0 ? t.bid - d : t.ask + d;
   double tp = dir > 0 ? t.ask + d * InpRR : t.bid - d * InpRR;
   MakeLine(NSL, sl, clrCrimson, "SL");
   MakeLine(NTP, tp, clrSeaGreen, "TP");
   ObjectSetDouble(0, NSL, OBJPROP_PRICE, sl);
   ObjectSetDouble(0, NTP, OBJPROP_PRICE, tp);
  }

void BuildPanel()
  {
   int x = InpX, y = InpY;
   string bg = P + "BG";
   if(ObjectFind(0, bg) < 0)
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, 300);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, 46 + NLINES * 19 + 40);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'6,34,46');
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_COLOR, C'63,120,145');
   ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, bg, OBJPROP_HIDDEN, true);

   MakeLabel(P + "T", x + 12, y + 8, 11, C'227,243,248');
   ObjectSetString(0, P + "T", OBJPROP_TEXT, "Meja Riset · Lot " + _Symbol);
   for(int i = 0; i < NLINES; i++)
      MakeLabel(P + "L" + IntegerToString(i), x + 12, y + 36 + i * 19, 9, clrWhite);

   int by = y + 40 + NLINES * 19;
   MakeButton(P + "EXE", "-", x + 12, by, 140, 28, C'217,16,92', clrWhite);
   MakeButton(P + "FLIP", "Balik arah", x + 158, by, 64, 28, C'12,52,68', clrWhite);
   MakeButton(P + "RESET", "Reset", x + 228, by, 60, 28, C'12,52,68', clrWhite);
  }

//+------------------------------------------------------------------+
void Calc()
  {
   gLastCalc = GetTickCount();
   MqlTick t;
   if(!SymbolInfoTick(_Symbol, t) || t.bid <= 0)
      return;
   if(ObjectFind(0, NSL) < 0 || ObjectFind(0, NTP) < 0)
      PlaceDefaultLines(1);

   double sl = ObjectGetDouble(0, NSL, OBJPROP_PRICE);
   double tp = ObjectGetDouble(0, NTP, OBJPROP_PRICE);
   gDir = sl < t.bid ? 1 : (sl > t.ask ? -1 : 0);
   for(int i = 0; i < NLINES; i++)
      SetLine(i, "");
   gLots = 0;

   if(gDir == 0)
     {
      SetLine(0, "Garis SL berada di dalam spread.", clrOrange);
      SetLine(1, "Tarik SL di bawah harga untuk BUY,", clrSilver);
      SetLine(2, "atau di atas harga untuk SELL.", clrSilver);
      ObjectSetString(0, P + "EXE", OBJPROP_TEXT, "-");
      ChartRedraw();
      return;
     }

   ENUM_ORDER_TYPE ot = gDir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double entry = gDir > 0 ? t.ask : t.bid;           // spread sudah termasuk di harga entry
   double slW   = sl - gDir * InpSlipPoints * _Point;  // SL terburuk setelah slippage
   double pl1   = 0;
   if(!OrderCalcProfit(ot, _Symbol, 1.0, entry, slW, pl1) || pl1 >= 0)
     {
      SetLine(0, "Gagal menghitung nilai per lot.", clrOrange);
      ChartRedraw();
      return;
     }
   double lossPerLot = -pl1;
   double eq   = AccountInfoDouble(ACCOUNT_EQUITY);
   double risk = InpRiskMoney > 0 ? InpRiskMoney : eq * InpRiskPercent / 100.0;
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0)
      step = vmin;
   double raw  = risk / lossPerLot;
   double lots = MathFloor(raw / step + 1e-9) * step;
   bool below  = false;
   if(lots < vmin)
     {
      lots = vmin;
      below = true;
     }
   if(lots > vmax)
      lots = vmax;
   lots = NormalizeDouble(lots, VolDigits(step));

   double lossW = lossPerLot * lots;
   gTpOk = gDir > 0 ? tp > entry : tp < entry;
   double tpPL = 0;
   if(gTpOk)
      OrderCalcProfit(ot, _Symbol, lots, entry, tp, tpPL);
   double margin = 0;
   OrderCalcMargin(ot, _Symbol, lots, entry, margin);
   double freeM  = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   double dist   = MathAbs(entry - sl) / _Point;
   long   stops  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);

   gLots = lots;
   gSL   = sl;
   gTP   = tp;
   gRisk = lossW;

   int vd = VolDigits(step);
   SetLine(0, (gDir > 0 ? "BUY  " : "SELL  ") + DoubleToString(lots, vd) + " lot", gDir > 0 ? C'120,200,255' : C'255,90,154');
   SetLine(1, "Risiko: " + Money(lossW) + "  (" + DoubleToString(lossW / eq * 100.0, 2) + "% equity)");
   SetLine(2, "Jarak SL: " + DoubleToString(dist, 0) + " point" + (InpSlipPoints > 0 ? " + slip " + IntegerToString(InpSlipPoints) : ""));
   SetLine(3, gTpOk ? "Target TP: +" + Money(tpPL) + "   R:R 1 : " + DoubleToString(tpPL / lossW, 2) : "TP di sisi yang salah, akan diabaikan.", gTpOk ? clrWhite : clrOrange);
   SetLine(4, "Margin: " + Money(margin) + "  (bebas " + Money(freeM) + ")", margin > freeM ? clrOrange : clrWhite);
   SetLine(5, "Hitungan mentah " + DoubleToString(raw, 4) + " lot, dibulatkan ke bawah.", clrSilver);
   if(below)
      SetLine(6, "Lot minimum melebihi batas risiko Anda!", clrOrange);
   else if(dist < stops)
      SetLine(6, "SL lebih dekat dari batas broker (" + IntegerToString(stops) + " point).", clrOrange);
   else
      SetLine(6, "Batas risiko: " + Money(risk), clrSilver);
   SetLine(7, "Spread saat ini: " + IntegerToString((int)MathRound((t.ask - t.bid) / _Point)) + " point", clrSilver);

   ObjectSetString(0, P + "EXE", OBJPROP_TEXT, (gDir > 0 ? "BUY " : "SELL ") + DoubleToString(lots, vd) + " lot");
   ObjectSetInteger(0, P + "EXE", OBJPROP_BGCOLOR, gDir > 0 ? C'12,90,140' : C'217,16,92');
   ObjectSetInteger(0, P + "EXE", OBJPROP_BORDER_COLOR, gDir > 0 ? C'12,90,140' : C'217,16,92');
   ChartRedraw();
  }

//+------------------------------------------------------------------+
void Execute()
  {
   Calc();
   if(gDir == 0 || gLots <= 0)
      return;
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
     {
      MessageBox("Algo Trading belum aktif. Aktifkan tombol Algo Trading di toolbar\n"
                 "dan centang 'Allow Algo Trading' di pengaturan EA.", "Meja Riset", MB_OK | MB_ICONWARNING);
      return;
     }
   double sl = NormPrice(gSL);
   double tp = gTpOk ? NormPrice(gTP) : 0.0;
   string txt = StringFormat("%s %s lot %s\nSL %s   TP %s\nRisiko terburuk %s\n\nKirim order sekarang?",
                             gDir > 0 ? "BUY" : "SELL",
                             DoubleToString(gLots, VolDigits(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP))),
                             _Symbol, DoubleToString(sl, _Digits),
                             tp > 0 ? DoubleToString(tp, _Digits) : "-", Money(gRisk));
   if(InpConfirm && MessageBox(txt, "Meja Riset", MB_YESNO | MB_ICONQUESTION) != IDYES)
      return;

   bool ok = gDir > 0 ? trade.Buy(gLots, _Symbol, 0.0, sl, tp, "Meja Riset")
                      : trade.Sell(gLots, _Symbol, 0.0, sl, tp, "Meja Riset");
   uint rc = trade.ResultRetcode();
   if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED))
      PrintFormat("Meja Riset: order terkirim, tiket %I64u", trade.ResultOrder());
   else
      MessageBox("Order gagal: " + trade.ResultRetcodeDescription() + " (" + IntegerToString(rc) + ")",
                 "Meja Riset", MB_OK | MB_ICONERROR);
  }

void Flip()
  {
   MqlTick t;
   if(!SymbolInfoTick(_Symbol, t))
      return;
   double mid = (t.bid + t.ask) / 2.0;
   double sl = ObjectGetDouble(0, NSL, OBJPROP_PRICE);
   double tp = ObjectGetDouble(0, NTP, OBJPROP_PRICE);
   ObjectSetDouble(0, NSL, OBJPROP_PRICE, 2.0 * mid - sl);
   ObjectSetDouble(0, NTP, OBJPROP_PRICE, 2.0 * mid - tp);
  }

//+------------------------------------------------------------------+
int OnInit()
  {
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetDeviationInPoints(InpSlipPoints > 0 ? InpSlipPoints : 30);
   BuildPanel();
   if(ObjectFind(0, NSL) < 0 || ObjectFind(0, NTP) < 0)
      PlaceDefaultLines(1);
   Calc();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   // Garis SL/TP dibiarkan saat ganti timeframe agar posisinya tidak hilang.
   if(reason == REASON_CHARTCHANGE || reason == REASON_PARAMETERS)
     {
      ObjectsDeleteAll(0, P + "L");
      return;
     }
   ObjectsDeleteAll(0, P);
   ChartRedraw();
  }

void OnTick()
  {
   if(GetTickCount() - gLastCalc > 300)
      Calc();
  }

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id == CHARTEVENT_OBJECT_DRAG && (sparam == NSL || sparam == NTP))
      Calc();
   else if(id == CHARTEVENT_OBJECT_CHANGE && (sparam == NSL || sparam == NTP))
      Calc();
   else if(id == CHARTEVENT_OBJECT_CLICK)
     {
      if(sparam == P + "EXE")
        {
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         Execute();
        }
      else if(sparam == P + "FLIP")
        {
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         Flip();
         Calc();
        }
      else if(sparam == P + "RESET")
        {
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         PlaceDefaultLines(gDir < 0 ? -1 : 1);
         Calc();
        }
     }
  }
//+------------------------------------------------------------------+
