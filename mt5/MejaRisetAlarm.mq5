//+------------------------------------------------------------------+
//| MejaRisetAlarm.mq5                                               |
//| Alarm setup entry ke Telegram untuk pemakaian pribadi.           |
//| - Aturan teknikal: harga, candle close, RSI, EMA/SMA, ATR.       |
//| - Aturan fundamental: hasil rilis kalender ekonomi MT5.          |
//| - Laporan otomatis: pengingat sebelum news dan hasil rilisnya.   |
//| EA ini TIDAK membuka posisi. Ia hanya mengirim pesan.            |
//+------------------------------------------------------------------+
#property copyright   "Meja Riset (pribadi)"
#property version     "1.00"
#property description "Kirim alarm BUY/SELL ke Telegram saat syarat teknikal dan/atau fundamental terpenuhi."
#property description "Aturan dikirim lewat chat Telegram (/tambah). EA tidak membuka posisi."

input string InpToken     = "";      // Token bot Telegram (dari @BotFather)
input string InpChatId    = "";      // Chat ID Telegram Anda
input string InpSymbol    = "";      // Simbol yang dipantau (kosong = simbol chart)
input double InpRiskPct   = 0.3;     // Risiko untuk saran lot (% equity)
input int    InpPollSec   = 3;       // Cek perintah Telegram tiap N detik
input bool   InpNewsAuto  = true;    // Kirim pengingat dan hasil rilis news AS otomatis
input int    InpRemindMin = 15;      // Pengingat N menit sebelum rilis
input ENUM_CALENDAR_EVENT_IMPORTANCE InpMinImp = CALENDAR_IMPORTANCE_HIGH; // Kepentingan minimum news
input string InpWatch     = "retail;cpi;ppi;pce;payroll;gdp;ism;fomc;fed;claims;unemployment;jolts;michigan"; // Kata kunci news tambahan (dipisah ;)
input string InpFile      = "MejaRisetAlarm.txt"; // File penyimpanan aturan (MQL5/Files)

//--- aturan
struct Rule
  {
   string            name;
   string            side;      // BUY, SELL, INFO
   string            tfs;
   ENUM_TIMEFRAMES   tf;
   string            conds;     // syarat dipisah &
   string            entry;
   string            sl;
   string            tp;
   string            note;
   bool              armed;
   datetime          added;
   datetime          fired;
  };
Rule R[];
const int MAXR = 30;

//--- cache kalender
struct NewsVal
  {
   ulong             id;
   string            name;
   string            lname;
   datetime          t;
   bool              hasA, hasF, hasP, hasRP;
   double            act, fc, prev, rprev;
   int               digits;
   string            unit;
   int               imp;
  };
NewsVal N[];
ulong   gRep[];
ulong   gRem[];

//--- indikator
string  HK[];
int     HV[];

string   gSym = "";
long     gOffset = 0;
bool     gPaused = false;
double   gPrevBid = 0;
string   gLast = "";
datetime gNewsAt = 0;
int      gTick = 0;
bool     gWebWarned = false;

//+------------------------------------------------------------------+
//| Utilitas teks                                                    |
//+------------------------------------------------------------------+
string Trim(string s)  { StringTrimLeft(s); StringTrimRight(s); return s; }
string Lower(string s) { StringToLower(s); return s; }
string Upper(string s) { StringToUpper(s); return s; }
string Sym(int code)   { return ShortToString((ushort)code); }
string UP()   { return Sym(0x25B2); }
string DN()   { return Sym(0x25BC); }
string DOT()  { return Sym(0x2022); }
string WARN() { return Sym(0x26A0); }
string CLK()  { return Sym(0x23F0); }

string Px(double v)          { return DoubleToString(v, (int)SymbolInfoInteger(gSym, SYMBOL_DIGITS)); }
string Fx(double v, int d)   { return DoubleToString(v, d); }

bool IsNumber(string s)
  {
   s = Trim(s);
   int n = StringLen(s);
   if(n == 0)
      return false;
   int dots = 0, digits = 0;
   for(int i = 0; i < n; i++)
     {
      ushort c = StringGetCharacter(s, i);
      if(c >= '0' && c <= '9')
         digits++;
      else
         if(c == '.')
            dots++;
         else
            if(!((c == '-' || c == '+') && i == 0))
               return false;
     }
   return digits > 0 && dots <= 1;
  }

double Num(string s)
  {
   s = Trim(s);
   StringReplace(s, ",", ".");
   return StringToDouble(s);
  }

string JsonEsc(string s)
  {
   string o = "";
   int n = StringLen(s);
   for(int i = 0; i < n; i++)
     {
      ushort c = StringGetCharacter(s, i);
      if(c == '"')
         o += "\\\"";
      else
         if(c == '\\')
            o += "\\\\";
         else
            if(c == '\n')
               o += "\\n";
            else
               if(c == '\r')
                  continue;
               else
                  if(c == '\t')
                     o += " ";
                  else
                     if(c < 32)
                        continue;
                     else
                        o += ShortToString(c);
     }
   return o;
  }

int HexVal(ushort c)
  {
   if(c >= '0' && c <= '9')
      return c - '0';
   if(c >= 'a' && c <= 'f')
      return c - 'a' + 10;
   if(c >= 'A' && c <= 'F')
      return c - 'A' + 10;
   return 0;
  }

// Baca string JSON mulai tepat setelah tanda kutip pembuka.
string JsonStr(const string s, int start)
  {
   string o = "";
   int n = StringLen(s);
   for(int i = start; i < n; i++)
     {
      ushort c = StringGetCharacter(s, i);
      if(c == '"')
         break;
      if(c == '\\' && i + 1 < n)
        {
         ushort e = StringGetCharacter(s, ++i);
         if(e == 'n')
            o += "\n";
         else
            if(e == 't')
               o += " ";
            else
               if(e == 'r')
                  continue;
               else
                  if(e == 'u' && i + 4 < n)
                    {
                     int v = 0;
                     for(int k = 1; k <= 4; k++)
                        v = v * 16 + HexVal(StringGetCharacter(s, i + k));
                     o += ShortToString((ushort)v);
                     i += 4;
                    }
                  else
                     o += ShortToString(e);
         continue;
        }
      o += ShortToString(c);
     }
   return o;
  }

// Angka setelah kunci JSON, mis. "update_id":
string JsonNum(const string s, const string key, int from)
  {
   int p = StringFind(s, key, from);
   if(p < 0)
      return "";
   p += StringLen(key);
   string o = "";
   int n = StringLen(s);
   for(int i = p; i < n; i++)
     {
      ushort c = StringGetCharacter(s, i);
      if((c >= '0' && c <= '9') || (c == '-' && o == ""))
         o += ShortToString(c);
      else
         if(c == ' ' && o == "")
            continue;
         else
            break;
     }
   return o;
  }

//+------------------------------------------------------------------+
//| Waktu                                                            |
//+------------------------------------------------------------------+
datetime ToWib(datetime server)
  {
   long off = (long)(TimeGMT() - TimeTradeServer());
   off = (long)MathRound(off / 900.0) * 900;
   return (datetime)(server + off + 7 * 3600);
  }
string Wib(datetime server) { return TimeToString(ToWib(server), TIME_MINUTES) + " WIB"; }

ENUM_TIMEFRAMES TfFrom(string s, bool &ok)
  {
   s = Upper(Trim(s));
   ok = true;
   if(s == "" || s == "M15")
      return PERIOD_M15;
   if(s == "M1")
      return PERIOD_M1;
   if(s == "M5")
      return PERIOD_M5;
   if(s == "M30")
      return PERIOD_M30;
   if(s == "H1")
      return PERIOD_H1;
   if(s == "H4")
      return PERIOD_H4;
   if(s == "D1")
      return PERIOD_D1;
   ok = false;
   return PERIOD_M15;
  }

//+------------------------------------------------------------------+
//| Telegram                                                         |
//+------------------------------------------------------------------+
bool WebFail(int code, const char &res[])
  {
   if(code == -1)
     {
      int e = GetLastError();
      if(e == 4014 && !gWebWarned)
        {
         Alert("MejaRisetAlarm: izinkan WebRequest untuk https://api.telegram.org di Tools > Options > Expert Advisors.");
         gWebWarned = true;
        }
      else
         if(e != 4014)
            Print("MejaRisetAlarm: WebRequest gagal, kode ", e);
      return true;
     }
   if(code != 200)
     {
      Print("MejaRisetAlarm: Telegram membalas HTTP ", code, " ", CharArrayToString(res, 0, WHOLE_ARRAY, CP_UTF8));
      return true;
     }
   return false;
  }

bool TgSend(string text)
  {
   gLast = TimeToString(TimeLocal(), TIME_MINUTES) + " " + StringSubstr(text, 0, 60);
   if(InpToken == "" || InpChatId == "")
     {
      Print(text);
      return false;
     }
   if(StringLen(text) > 3900)
      text = StringSubstr(text, 0, 3900) + "\n...";
   string url  = "https://api.telegram.org/bot" + InpToken + "/sendMessage";
   string body = "{\"chat_id\":\"" + Trim(InpChatId) + "\",\"text\":\"" + JsonEsc(text) + "\",\"disable_web_page_preview\":true}";
   char data[], res[];
   string rh;
   int n = StringToCharArray(body, data, 0, WHOLE_ARRAY, CP_UTF8);
   if(n > 0)
      ArrayResize(data, n - 1);
   ResetLastError();
   int code = WebRequest("POST", url, "Content-Type: application/json\r\n", 8000, data, res, rh);
   return !WebFail(code, res);
  }

void HandleCmd(string text);

void TgPoll(bool drain)
  {
   if(InpToken == "" || InpChatId == "")
      return;
   string url = "https://api.telegram.org/bot" + InpToken + "/getUpdates?timeout=0&limit=20&allowed_updates=%5B%22message%22%5D";
   if(gOffset != 0)
      url += "&offset=" + IntegerToString(gOffset);
   char data[], res[];
   string rh;
   ResetLastError();
   int code = WebRequest("GET", url, "", 8000, data, res, rh);
   if(WebFail(code, res))
      return;
   string s = CharArrayToString(res, 0, WHOLE_ARRAY, CP_UTF8);
   string key = "\"update_id\":";
   int p = StringFind(s, key);
   while(p >= 0)
     {
      int q = StringFind(s, key, p + 1);
      string seg = (q < 0) ? StringSubstr(s, p) : StringSubstr(s, p, q - p);
      long uid = StringToInteger(JsonNum(seg, key, 0));
      if(uid + 1 > gOffset)
         gOffset = uid + 1;
      if(!drain)
        {
         string chat = JsonNum(seg, "\"chat\":{\"id\":", 0);
         int tp = StringFind(seg, "\"text\":\"");
         if(chat == Trim(InpChatId) && tp >= 0)
            HandleCmd(JsonStr(seg, tp + 8));
        }
      p = q;
     }
  }

//+------------------------------------------------------------------+
//| Kalender ekonomi                                                 |
//+------------------------------------------------------------------+
bool InU(const ulong &a[], ulong v)
  {
   for(int i = ArraySize(a) - 1; i >= 0; i--)
      if(a[i] == v)
         return true;
   return false;
  }
void AddU(ulong &a[], ulong v)
  {
   int n = ArraySize(a);
   if(n > 400)
     {
      ArrayRemove(a, 0, 200);
      n = ArraySize(a);
     }
   ArrayResize(a, n + 1);
   a[n] = v;
  }

string UnitOf(const MqlCalendarEvent &ev)
  {
   string u = "";
   if(ev.multiplier == CALENDAR_MULTIPLIER_THOUSANDS)
      u = "K";
   else
      if(ev.multiplier == CALENDAR_MULTIPLIER_MILLIONS)
         u = "M";
      else
         if(ev.multiplier == CALENDAR_MULTIPLIER_BILLIONS)
            u = "B";
   if(ev.unit == CALENDAR_UNIT_PERCENT)
      u += "%";
   return u;
  }

void RefreshNews()
  {
   MqlCalendarValue v[];
   datetime now = TimeTradeServer();
   ResetLastError();
   int n = CalendarValueHistory(v, now - 36 * 3600, now + 30 * 3600, "US");
   if(n < 0)
      return;
   ArrayResize(N, 0);
   for(int i = 0; i < n; i++)
     {
      MqlCalendarEvent ev;
      if(!CalendarEventById(v[i].event_id, ev))
         continue;
      int k = ArraySize(N);
      ArrayResize(N, k + 1);
      N[k].id     = v[i].id;
      N[k].name   = ev.name;
      N[k].lname  = Lower(ev.name);
      N[k].t      = v[i].time;
      N[k].hasA   = v[i].actual_value != LONG_MIN;
      N[k].hasF   = v[i].forecast_value != LONG_MIN;
      N[k].hasP   = v[i].prev_value != LONG_MIN;
      N[k].hasRP  = v[i].revised_prev_value != LONG_MIN;
      N[k].act    = N[k].hasA  ? v[i].actual_value / 1e6 : 0;
      N[k].fc     = N[k].hasF  ? v[i].forecast_value / 1e6 : 0;
      N[k].prev   = N[k].hasP  ? v[i].prev_value / 1e6 : 0;
      N[k].rprev  = N[k].hasRP ? v[i].revised_prev_value / 1e6 : 0;
      N[k].digits = (int)ev.digits;
      N[k].unit   = UnitOf(ev);
      N[k].imp    = (int)ev.importance;
     }
   gNewsAt = TimeLocal();
  }

bool Important(const NewsVal &x)
  {
   if(x.imp >= (int)InpMinImp)
      return true;
   if(x.imp < (int)CALENDAR_IMPORTANCE_MODERATE)
      return false;
   string w[];
   int n = StringSplit(Lower(InpWatch), ';', w);
   for(int i = 0; i < n; i++)
     {
      string k = Trim(w[i]);
      if(k != "" && StringFind(x.lname, k) >= 0)
         return true;
     }
   return false;
  }

string NV(const NewsVal &x, double v) { return Fx(v, x.digits) + x.unit; }

// Naik = hawkish untuk sebagian besar data; terbalik untuk pengangguran dan klaim.
bool Inverse(const NewsVal &x)
  {
   return StringFind(x.lname, "unemployment") >= 0 || StringFind(x.lname, "jobless") >= 0 || StringFind(x.lname, "claims") >= 0;
  }

string ReleaseLine(const NewsVal &x)
  {
   string s = DOT() + " " + x.name + ": " + NV(x, x.act);
   if(x.hasF)
      s += " (konsensus " + NV(x, x.fc) + ")";
   if(x.hasP)
     {
      if(x.hasRP && MathAbs(x.rprev - x.prev) > 1e-9)
         s += "\n   Bulan lalu direvisi " + NV(x, x.prev) + " -> " + NV(x, x.rprev) + (x.rprev > x.prev ? " (naik)" : " (turun)");
      else
         s += ", sebelumnya " + NV(x, x.prev);
     }
   if(x.hasF)
     {
      double d = x.act - x.fc;
      double tol = MathPow(10, -x.digits) / 2.0;
      if(MathAbs(d) <= tol)
         s += "\n   Sesuai konsensus: arah ditentukan revisi dan data lain.";
      else
        {
         bool hawk = (d > 0) != Inverse(x);
         s += "\n   " + (d > 0 ? "Di atas" : "Di bawah") + " konsensus (" + (d > 0 ? "+" : "") + Fx(d, x.digits) + ") -> condong "
              + (hawk ? "hawkish: USD naik, emas tertekan " + DN() : "dovish: USD turun, emas terangkat " + UP());
        }
     }
   return s;
  }

void NewsAlerts()
  {
   if(!InpNewsAuto)
      return;
   datetime now = TimeTradeServer();
   string rel = "", rem = "";
   for(int i = 0; i < ArraySize(N); i++)
     {
      if(!Important(N[i]))
         continue;
      if(N[i].hasA && N[i].t <= now + 60 && N[i].t >= now - 20 * 60 && !InU(gRep, N[i].id))
        {
         rel += ReleaseLine(N[i]) + "\n";
         AddU(gRep, N[i].id);
        }
      else
         if(!N[i].hasA && N[i].t > now && N[i].t - now <= InpRemindMin * 60 && !InU(gRem, N[i].id))
           {
            rem += DOT() + " " + Wib(N[i].t) + "  " + N[i].name;
            if(N[i].hasF)
               rem += " | kons " + NV(N[i], N[i].fc);
            if(N[i].hasP)
               rem += " | seb " + NV(N[i], N[i].prev);
            rem += "\n";
            AddU(gRem, N[i].id);
           }
     }
   if(rem != "")
      TgSend(CLK() + " News AS sebentar lagi\n" + rem + "\nJangan entry sebelum rilis. Tunggu candle M15 pertama dan cek US2Y/DXY.");
   if(rel != "")
      TgSend("HASIL RILIS AS\n" + rel + "\n" + gSym + " " + Px(SymbolInfoDouble(gSym, SYMBOL_BID)) + "\nIni arah teori. Konfirmasi dengan US2Y, DXY, dan close candle M15.");
  }

// Tandai semua rilis lama agar tidak dikirim ulang saat EA baru dipasang.
void MarkOld()
  {
   datetime now = TimeTradeServer();
   for(int i = 0; i < ArraySize(N); i++)
     {
      if(N[i].hasA && N[i].t < now - 120)
         AddU(gRep, N[i].id);
      if(N[i].t <= now)
         AddU(gRem, N[i].id);
     }
  }

// Nilai news terbaru (sudah rilis) yang namanya mengandung kata kunci.
bool NewsFind(string key, NewsVal &out)
  {
   key = Lower(Trim(key));
   datetime best = 0;
   bool ok = false;
   datetime now = TimeTradeServer();
   for(int i = 0; i < ArraySize(N); i++)
      if(N[i].hasA && N[i].t <= now && StringFind(N[i].lname, key) >= 0 && N[i].t > best)
        {
         best = N[i].t;
         out = N[i];
         ok = true;
        }
   return ok;
  }

//+------------------------------------------------------------------+
//| Indikator dan nilai suku syarat                                  |
//+------------------------------------------------------------------+
int Handle(string kind, ENUM_TIMEFRAMES tf, int per)
  {
   string k = kind + "|" + IntegerToString((int)tf) + "|" + IntegerToString(per);
   for(int i = 0; i < ArraySize(HK); i++)
      if(HK[i] == k)
         return HV[i];
   int h = INVALID_HANDLE;
   if(kind == "rsi")
      h = iRSI(gSym, tf, per, PRICE_CLOSE);
   else
      if(kind == "ema")
         h = iMA(gSym, tf, per, 0, MODE_EMA, PRICE_CLOSE);
      else
         if(kind == "sma")
            h = iMA(gSym, tf, per, 0, MODE_SMA, PRICE_CLOSE);
         else
            if(kind == "atr")
               h = iATR(gSym, tf, per);
   if(h == INVALID_HANDLE)
      return h;
   int n = ArraySize(HK);
   ArrayResize(HK, n + 1);
   ArrayResize(HV, n + 1);
   HK[n] = k;
   HV[n] = h;
   return h;
  }

// Jenis suku: 0 tidak valid, 1 angka, 2 harga sekarang, 3 bar, 4 indikator, 5 news
int TermKind(string t, string &kind, int &per)
  {
   t = Lower(Trim(t));
   kind = "";
   per = 0;
   if(IsNumber(t))
      return 1;
   if(t == "bid" || t == "ask" || t == "harga")
     {
      kind = (t == "ask") ? "ask" : "bid";
      return 2;
     }
   if(t == "close" || t == "open" || t == "high" || t == "low")
     {
      kind = t;
      return 3;
     }
   if(StringFind(t, "news:") == 0 || StringFind(t, "surp:") == 0)
     {
      kind = StringSubstr(t, 0, 4);
      return StringLen(Trim(StringSubstr(t, 5))) > 0 ? 5 : 0;
     }
   string pre[] = {"rsi", "ema", "sma", "atr"};
   for(int i = 0; i < 4; i++)
      if(StringFind(t, pre[i]) == 0)
        {
         string d = StringSubstr(t, 3);
         if(!IsNumber(d))
            return 0;
         per = (int)StringToInteger(d);
         if(per < 1 || per > 500)
            return 0;
         kind = pre[i];
         return 4;
        }
   return 0;
  }

bool TermVal(string t, ENUM_TIMEFRAMES tf, int shift, double &v, string &info)
  {
   string kind;
   int per;
   int k = TermKind(t, kind, per);
   info = "";
   if(k == 1)
     {
      v = Num(t);
      return true;
     }
   if(k == 2)
     {
      if(shift == 1)
         v = SymbolInfoDouble(gSym, kind == "ask" ? SYMBOL_ASK : SYMBOL_BID);
      else
         v = gPrevBid;
      return v > 0;
     }
   if(k == 3)
     {
      if(kind == "close")
         v = iClose(gSym, tf, shift);
      else
         if(kind == "open")
            v = iOpen(gSym, tf, shift);
         else
            if(kind == "high")
               v = iHigh(gSym, tf, shift);
            else
               v = iLow(gSym, tf, shift);
      return v > 0;
     }
   if(k == 4)
     {
      int h = Handle(kind, tf, per);
      if(h == INVALID_HANDLE)
         return false;
      double b[1];
      if(CopyBuffer(h, 0, shift, 1, b) != 1)
         return false;
      v = b[0];
      return v != EMPTY_VALUE;
     }
   if(k == 5)
     {
      NewsVal x;
      if(!NewsFind(StringSubstr(Lower(Trim(t)), 5), x))
         return false;
      if(kind == "news")
        {
         v = x.act;
         info = x.name + " " + NV(x, x.act);
         return true;
        }
      if(!x.hasF)
         return false;
      v = x.act - x.fc;
      info = x.name + " " + NV(x, x.act) + " vs " + NV(x, x.fc);
      return true;
     }
   return false;
  }

// Pecah syarat menjadi kiri, operator, kanan. Operator: >= <= > < >> (memotong naik) << (memotong turun)
bool SplitCond(string c, string &l, string &op, string &r)
  {
   int n = StringLen(c);
   for(int i = 0; i < n; i++)
     {
      ushort ch = StringGetCharacter(c, i);
      if(ch == '>' || ch == '<')
        {
         ushort nx = (i + 1 < n) ? StringGetCharacter(c, i + 1) : 0;
         if(nx == ch || nx == '=')
            op = ShortToString(ch) + ShortToString(nx);
         else
            op = ShortToString(ch);
         l = Trim(StringSubstr(c, 0, i));
         r = Trim(StringSubstr(c, i + StringLen(op)));
         return l != "" && r != "";
        }
     }
   return false;
  }

bool CondValid(string c, string &why)
  {
   string l, op, r, kd;
   int per;
   if(!SplitCond(c, l, op, r))
     {
      why = "tidak ada operator (>=, <=, >, <, >>, <<): " + c;
      return false;
     }
   if(TermKind(l, kd, per) == 0)
     {
      why = "tidak dikenal: " + l;
      return false;
     }
   if(TermKind(r, kd, per) == 0)
     {
      why = "tidak dikenal: " + r;
      return false;
     }
   return true;
  }

bool UsesBar(string c)
  {
   string l, op, r, kd;
   int per;
   if(!SplitCond(c, l, op, r))
      return false;
   int a = TermKind(l, kd, per), b = TermKind(r, kd, per);
   return a == 3 || a == 4 || b == 3 || b == 4;
  }

bool EvalCond(string c, ENUM_TIMEFRAMES tf, string &shown)
  {
   string l, op, r, il, ir, x1, x2;
   if(!SplitCond(c, l, op, r))
      return false;
   double a1, b1;
   if(!TermVal(l, tf, 1, a1, il) || !TermVal(r, tf, 1, b1, ir))
      return false;
   bool ok = false;
   if(op == ">=")
      ok = a1 >= b1;
   else
      if(op == "<=")
         ok = a1 <= b1;
      else
         if(op == ">")
            ok = a1 > b1;
         else
            if(op == "<")
               ok = a1 < b1;
            else
              {
               double a2, b2;
               if(!TermVal(l, tf, 2, a2, x1) || !TermVal(r, tf, 2, b2, x2))
                  return false;
               if(op == ">>")
                  ok = a1 > b1 && a2 <= b2;
               else
                  if(op == "<<")
                     ok = a1 < b1 && a2 >= b2;
              }
   string inf = (il != "") ? il : (ir != "" ? ir : "");
   shown = DOT() + " " + c + "  [" + (inf != "" ? inf : Fx(a1, 2) + " vs " + Fx(b1, 2)) + "]";
   return ok;
  }

//+------------------------------------------------------------------+
//| Aturan: parse, simpan, evaluasi                                  |
//+------------------------------------------------------------------+
string RuleLine(const Rule &r)
  {
   return r.name + " | " + r.side + " | " + r.tfs + " | " + r.conds + " | " + r.entry + " | " + r.sl + " | " + r.tp + " | " + r.note;
  }

int FindRule(string name)
  {
   name = Lower(Trim(name));
   for(int i = 0; i < ArraySize(R); i++)
      if(Lower(R[i].name) == name)
         return i;
   return -1;
  }

bool ParseRule(string line, Rule &r, string &why)
  {
   string f[];
   int n = StringSplit(line, '|', f);
   if(n < 4)
     {
      why = "minimal 4 bagian: nama | sisi | TF | syarat";
      return false;
     }
   for(int i = 0; i < n; i++)
      f[i] = Trim(f[i]);
   r.name = f[0];
   StringReplace(r.name, " ", "-");
   if(r.name == "")
     {
      why = "nama kosong";
      return false;
     }
   r.side = Upper(f[1]);
   if(r.side != "BUY" && r.side != "SELL" && r.side != "INFO")
     {
      why = "sisi harus BUY, SELL, atau INFO";
      return false;
     }
   bool ok;
   r.tf = TfFrom(f[2], ok);
   if(!ok)
     {
      why = "TF harus M1, M5, M15, M30, H1, H4, atau D1";
      return false;
     }
   r.tfs = (f[2] == "") ? "M15" : Upper(f[2]);
   string cs[];
   int m = StringSplit(f[3], '&', cs);
   if(m < 1 || Trim(f[3]) == "")
     {
      why = "syarat kosong";
      return false;
     }
   string joined = "";
   for(int i = 0; i < m; i++)
     {
      string c = Trim(cs[i]);
      if(c == "")
         continue;
      if(!CondValid(c, why))
         return false;
      joined += (joined == "" ? "" : " & ") + c;
     }
   r.conds = joined;
   r.entry = n > 4 ? f[4] : "";
   r.sl    = n > 5 ? f[5] : "";
   r.tp    = n > 6 ? f[6] : "";
   r.note  = n > 7 ? f[7] : "";
   r.armed = true;
   r.added = TimeCurrent();
   r.fired = 0;
   return true;
  }

void SaveRules()
  {
   int h = FileOpen(InpFile, FILE_WRITE | FILE_TXT);
   if(h == INVALID_HANDLE)
     {
      Print("MejaRisetAlarm: gagal menyimpan aturan, kode ", GetLastError());
      return;
     }
   for(int i = 0; i < ArraySize(R); i++)
      FileWriteString(h, (R[i].armed ? "1" : "0") + "~" + IntegerToString((long)R[i].added) + "~" + RuleLine(R[i]) + "\r\n");
   FileClose(h);
  }

void LoadRules()
  {
   ArrayResize(R, 0);
   if(!FileIsExist(InpFile))
      return;
   int h = FileOpen(InpFile, FILE_READ | FILE_TXT);
   if(h == INVALID_HANDLE)
      return;
   while(!FileIsEnding(h))
     {
      string s = FileReadString(h);
      string p[];
      if(StringSplit(s, '~', p) < 3)
         continue;
      Rule r;
      string why;
      if(!ParseRule(p[2], r, why))
         continue;
      r.armed = p[0] == "1";
      r.added = (datetime)StringToInteger(p[1]);
      int n = ArraySize(R);
      ArrayResize(R, n + 1);
      R[n] = r;
     }
   FileClose(h);
  }

double EntryPrice(const Rule &r)
  {
   string e = Trim(r.entry);
   int d = StringFind(e, "-", 1);
   if(d > 0)
      return (Num(StringSubstr(e, 0, d)) + Num(StringSubstr(e, d + 1))) / 2.0;
   if(IsNumber(e))
      return Num(e);
   return SymbolInfoDouble(gSym, r.side == "BUY" ? SYMBOL_ASK : SYMBOL_BID);
  }

string LotText(const Rule &r)
  {
   if(r.side == "INFO" || !IsNumber(r.sl))
      return "";
   double en = EntryPrice(r), sl = Num(r.sl);
   bool buy = r.side == "BUY";
   if((buy && sl >= en) || (!buy && sl <= en))
      return WARN() + " SL ada di sisi yang salah untuk " + r.side + ".";
   double pl = 0, sp = 0;
   if(!OrderCalcProfit(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, gSym, 1.0, en, sl, pl))
      return "";
   double bid = SymbolInfoDouble(gSym, SYMBOL_BID), ask = SymbolInfoDouble(gSym, SYMBOL_ASK);
   OrderCalcProfit(ORDER_TYPE_BUY, gSym, 1.0, ask, bid, sp);
   double per = MathAbs(pl) + MathAbs(sp);
   if(per <= 0)
      return "";
   double risk = AccountInfoDouble(ACCOUNT_EQUITY) * InpRiskPct / 100.0;
   double step = SymbolInfoDouble(gSym, SYMBOL_VOLUME_STEP), vmin = SymbolInfoDouble(gSym, SYMBOL_VOLUME_MIN);
   double lots = (step > 0) ? MathFloor(risk / per / step) * step : risk / per;
   int vd = (step >= 1) ? 0 : (step >= 0.1 ? 1 : 2);
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   string s = "Saran lot: " + DoubleToString(lots, vd) + " (risiko " + Fx(InpRiskPct, 2) + "% = " + Fx(risk, 0) + " " + cur
              + ", jarak SL " + Px(MathAbs(en - sl)) + " + spread)";
   if(lots < vmin)
      s += "\n" + WARN() + " Di bawah lot minimum " + DoubleToString(vmin, vd) + ". SL terlalu jauh untuk risiko ini.";
   return s;
  }

void Fire(int i, string detail)
  {
   Rule r = R[i];
   string head = (r.side == "BUY") ? UP() + " BUY SIAP" : (r.side == "SELL" ? DN() + " SELL SIAP" : "INFO");
   double bid = SymbolInfoDouble(gSym, SYMBOL_BID), ask = SymbolInfoDouble(gSym, SYMBOL_ASK);
   string m = head + " - " + r.name + "\n"
              + gSym + " " + r.tfs + " | Bid " + Px(bid) + " | spread " + Px(ask - bid) + " | " + Wib(TimeTradeServer()) + "\n\n"
              + "Syarat terpenuhi:\n" + detail;
   if(r.entry != "" || r.sl != "" || r.tp != "")
      m += "\nEntry " + (r.entry != "" ? r.entry : "pasar") + " | SL " + (r.sl != "" ? r.sl : "-") + " | TP " + (r.tp != "" ? r.tp : "-");
   string lt = LotText(r);
   if(lt != "")
      m += "\n" + lt;
   if(r.note != "")
      m += "\nCatatan: " + r.note;
   if(r.side != "INFO")
      m += "\n\nCek US2Y dan DXY sebelum entry. EA tidak membuka posisi. /aktifkan " + r.name + " untuk memasang lagi.";
   TgSend(m);
   R[i].armed = false;
   R[i].fired = TimeCurrent();
   SaveRules();
  }

void EvalRules()
  {
   for(int i = 0; i < ArraySize(R); i++)
     {
      if(!R[i].armed)
         continue;
      string cs[];
      int m = StringSplit(R[i].conds, '&', cs);
      bool all = m > 0, bar = false;
      string detail = "";
      for(int k = 0; k < m && all; k++)
        {
         string c = Trim(cs[k]), sh;
         if(c == "")
            continue;
         if(UsesBar(c))
            bar = true;
         if(!EvalCond(c, R[i].tf, sh))
            all = false;
         else
            detail += sh + "\n";
        }
      if(!all)
         continue;
      // Syarat candle hanya dihitung dari candle yang ditutup setelah alarm dipasang.
      if(bar)
        {
         datetime closeT = iTime(gSym, R[i].tf, 1) + PeriodSeconds(R[i].tf);
         if(closeT <= R[i].added)
            continue;
        }
      Fire(i, detail);
     }
  }

//+------------------------------------------------------------------+
//| Perintah Telegram                                                |
//+------------------------------------------------------------------+
string HelpText()
  {
   return "MEJA RISET ALARM - perintah\n"
          "/tambah <aturan>  pasang alarm (boleh beberapa baris)\n"
          "/daftar  lihat semua alarm\n"
          "/hapus <nama> atau /hapus semua\n"
          "/aktifkan <nama> atau /aktifkan semua  pasang lagi alarm yang sudah bunyi\n"
          "/jeda  /lanjut  hentikan atau jalankan pemantauan\n"
          "/harga  harga dan spread sekarang\n"
          "/berita  news AS hari ini dan besok\n"
          "/cari <kata>  cari nama news untuk syarat news:\n\n"
          "FORMAT ATURAN\n"
          "nama | BUY/SELL/INFO | TF | syarat & syarat | entry | SL | TP | catatan\n\n"
          "Syarat:\n"
          "bid>=3704  harga sekarang\n"
          "close<3640  candle TF ditutup di bawah\n"
          "close>>3668  candle memotong naik (<< memotong turun)\n"
          "rsi14<30, ema9>>ema21, close>ema50, atr14>5\n"
          "news:retail control>=0.6  nilai rilis\n"
          "surp:retail control>=0.2  rilis dikurangi konsensus\n\n"
          "Contoh:\n"
          "/tambah RS-sell | SELL | M15 | close<3640 & surp:retail control>=0.2 | 3640-3645 | 3660 | 3625,3600 | tunggu retest";
  }

string ListText()
  {
   if(ArraySize(R) == 0)
      return "Belum ada alarm. Kirim /bantuan untuk format.";
   string s = "ALARM (" + IntegerToString(ArraySize(R)) + ")" + (gPaused ? " - DIJEDA" : "") + "\n";
   for(int i = 0; i < ArraySize(R); i++)
      s += (R[i].armed ? "[aktif] " : "[sudah bunyi " + TimeToString(ToWib(R[i].fired), TIME_MINUTES) + "] ") + RuleLine(R[i]) + "\n";
   return s;
  }

string NewsText(string key, bool all)
  {
   datetime now = TimeTradeServer();
   string s = "";
   int c = 0;
   for(int i = 0; i < ArraySize(N) && c < 40; i++)
     {
      if(key != "" && StringFind(N[i].lname, Lower(key)) < 0)
         continue;
      if(key == "" && (!Important(N[i]) || N[i].t < now - 12 * 3600))
         continue;
      s += TimeToString(ToWib(N[i].t), TIME_DATE | TIME_MINUTES) + "  " + N[i].name;
      if(N[i].hasA)
         s += " = " + NV(N[i], N[i].act);
      if(N[i].hasF)
         s += " | kons " + NV(N[i], N[i].fc);
      if(N[i].hasP)
         s += " | seb " + NV(N[i], N[i].hasRP ? N[i].rprev : N[i].prev);
      s += "\n";
      c++;
     }
   if(s == "")
      return key == "" ? "Tidak ada news AS penting dalam jangka dekat." : "Tidak ada news AS berisi \"" + key + "\" dalam 36 jam terakhir sampai 30 jam ke depan.";
   return (key == "" ? "NEWS AS PENTING (WIB)\n" : "HASIL CARI \"" + key + "\" (pakai bagian nama ini di news: atau surp:)\n") + s;
  }

void AddRules(string body)
  {
   string lines[];
   int n = StringSplit(body, '\n', lines);
   string out = "";
   int ok = 0;
   for(int i = 0; i < n; i++)
     {
      string ln = Trim(lines[i]);
      if(StringFind(Lower(ln), "/tambah") == 0)
         ln = Trim(StringSubstr(ln, StringFind(ln, " ") >= 0 ? StringFind(ln, " ") : StringLen(ln)));
      if(ln == "")
         continue;
      Rule r;
      string why;
      if(!ParseRule(ln, r, why))
        {
         out += "X Gagal: " + why + "\n   " + ln + "\n";
         continue;
        }
      int k = FindRule(r.name);
      if(k < 0)
        {
         if(ArraySize(R) >= MAXR)
           {
            out += "X Penuh (maks " + IntegerToString(MAXR) + "). Hapus alarm lama dulu.\n";
            continue;
           }
         k = ArraySize(R);
         ArrayResize(R, k + 1);
        }
      R[k] = r;
      ok++;
      out += "OK " + r.side + " " + r.name + " (" + r.tfs + "): " + r.conds + "\n";
     }
   if(ok > 0)
      SaveRules();
   TgSend(out == "" ? "Tidak ada aturan yang terbaca. Kirim /bantuan untuk format." : out);
  }

void HandleCmd(string text)
  {
   text = Trim(text);
   if(text == "")
      return;
   int sp = StringFind(text, " "), nl = StringFind(text, "\n");
   int cut = (sp < 0) ? nl : (nl < 0 ? sp : MathMin(sp, nl));
   string cmd = Lower(cut < 0 ? text : StringSubstr(text, 0, cut));
   string arg = cut < 0 ? "" : Trim(StringSubstr(text, cut + 1));
   int at = StringFind(cmd, "@");
   if(at > 0)
      cmd = StringSubstr(cmd, 0, at);

   if(cmd == "/start" || cmd == "/bantuan" || cmd == "/help")
      TgSend(HelpText());
   else
      if(cmd == "/tambah")
         AddRules(arg);
      else
         if(cmd == "/daftar")
            TgSend(ListText());
         else
            if(cmd == "/hapus")
              {
               if(Lower(arg) == "semua")
                 {
                  ArrayResize(R, 0);
                  SaveRules();
                  TgSend("Semua alarm dihapus.");
                 }
               else
                 {
                  int k = FindRule(arg);
                  if(k < 0)
                     TgSend("Alarm \"" + arg + "\" tidak ditemukan. Lihat /daftar.");
                  else
                    {
                     ArrayRemove(R, k, 1);
                     SaveRules();
                     TgSend("Alarm \"" + arg + "\" dihapus.");
                    }
                 }
              }
            else
               if(cmd == "/aktifkan")
                 {
                  int c = 0;
                  for(int i = 0; i < ArraySize(R); i++)
                     if(Lower(arg) == "semua" || Lower(R[i].name) == Lower(arg))
                       {
                        R[i].armed = true;
                        R[i].added = TimeCurrent();
                        c++;
                       }
                  SaveRules();
                  TgSend(c > 0 ? IntegerToString(c) + " alarm dipasang lagi." : "Alarm \"" + arg + "\" tidak ditemukan. Lihat /daftar.");
                 }
               else
                  if(cmd == "/jeda")
                    {
                     gPaused = true;
                     TgSend("Pemantauan alarm dijeda. Laporan news tetap jalan. /lanjut untuk menjalankan lagi.");
                    }
                  else
                     if(cmd == "/lanjut")
                       {
                        gPaused = false;
                        TgSend("Pemantauan alarm berjalan lagi.");
                       }
                     else
                        if(cmd == "/harga")
                          {
                           double b = SymbolInfoDouble(gSym, SYMBOL_BID), a = SymbolInfoDouble(gSym, SYMBOL_ASK);
                           TgSend(gSym + "  Bid " + Px(b) + "  Ask " + Px(a) + "  spread " + Px(a - b) + "\n" + Wib(TimeTradeServer())
                                  + "\nAlarm aktif: " + IntegerToString(ArraySize(R)) + (gPaused ? " (dijeda)" : ""));
                          }
                        else
                           if(cmd == "/berita")
                             {
                              RefreshNews();
                              TgSend(NewsText("", true));
                             }
                           else
                              if(cmd == "/cari")
                                {
                                 RefreshNews();
                                 TgSend(arg == "" ? "Contoh: /cari retail" : NewsText(arg, true));
                                }
                              else
                                 if(StringFind(text, "|") > 0)
                                    AddRules(text);
                                 else
                                    TgSend("Perintah tidak dikenal. Kirim /bantuan.");
  }

//+------------------------------------------------------------------+
//| Siklus EA                                                        |
//+------------------------------------------------------------------+
void Status()
  {
   int armed = 0;
   for(int i = 0; i < ArraySize(R); i++)
      if(R[i].armed)
         armed++;
   Comment("Meja Riset Alarm | ", gSym, " | alarm aktif ", armed, "/", ArraySize(R), (gPaused ? " | DIJEDA" : ""),
           "\nTelegram: ", (InpToken == "" || InpChatId == "") ? "belum diisi" : "tersambung",
           " | news: ", InpNewsAuto ? "otomatis" : "mati",
           "\nPesan terakhir: ", gLast);
  }

int OnInit()
  {
   gSym = (InpSymbol == "") ? _Symbol : InpSymbol;
   if(!SymbolSelect(gSym, true))
     {
      Alert("MejaRisetAlarm: simbol ", gSym, " tidak ada di broker ini.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpToken == "" || InpChatId == "")
      Alert("MejaRisetAlarm: isi Token bot dan Chat ID di pengaturan EA agar pesan terkirim ke Telegram.");
   LoadRules();
   RefreshNews();
   MarkOld();
   TgPoll(true);
   EventSetTimer(1);
   TgSend("Meja Riset Alarm aktif di " + gSym + ". Alarm tersimpan: " + IntegerToString(ArraySize(R)) + ". Kirim /bantuan untuk perintah.");
   Status();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   for(int i = 0; i < ArraySize(HV); i++)
      IndicatorRelease(HV[i]);
   ArrayResize(HK, 0);
   ArrayResize(HV, 0);
   Comment("");
  }

void OnTimer()
  {
   gTick++;
   double bid = SymbolInfoDouble(gSym, SYMBOL_BID);
   if(gTick % MathMax(1, InpPollSec) == 0)
      TgPoll(false);
   if(gTick % 20 == 0)
     {
      RefreshNews();
      NewsAlerts();
     }
   if(!gPaused)
      EvalRules();
   if(bid > 0)
      gPrevBid = bid;
   if(gTick % 5 == 0)
      Status();
  }

void OnTick() {}
//+------------------------------------------------------------------+
