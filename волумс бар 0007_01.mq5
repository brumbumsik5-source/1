//+------------------------------------------------------------------+
//|          TickClusterPersistent_EA.mq5                            |
//|   Volume Profile-style tick clustering using OBJ_TREND lines.     |
//|   Shows POC as short horizontal lines from candle center.         |
//+------------------------------------------------------------------+
#property copyright "2026"
#property version   "2.50"
#property strict

//--- Input parameters
input int    BinSizePoints               = 10;        // Bin width in points (e.g., 10 = 0.0010 for EURUSD)
input bool   ShowOnlyPeakForClosedCandles = true;      // If true, show only POC (orange line) for closed candles
input double LineLengthSec                = 2.0;       // Max line length in seconds (e.g., 2.0)
input bool   GrowGradually                = true;      // If true, lines grow gradually with each tick

//--- Structure for storing individual tick data
struct TickData
{
   datetime time;
   double   price;
};

//--- Global array for tick data within the active candle
TickData ticksInCandle[];

//--- Structure for storing tick clustering results for a closed candle
struct CandleCluster
{
   datetime candleOpen;
   double   candleLow;
   double   candleHigh;
   int      clusterCounts[]; // Dynamic array holding tick counts per bin
   int      numBins;         // Actual number of bins used
   int      totalTicks;      // Total ticks in this candle
};

//--- Global array for storing clusters from closed candles
CandleCluster closedClusters[];

//--- Global variable to keep track of the active candle's open time
datetime currentCandleTime = 0;

//+------------------------------------------------------------------+
//| Returns a unique prefix for object names based on chart info     |
//+------------------------------------------------------------------+
string GetUniquePrefix()
{
   return(Symbol() + "_" + IntegerToString((int)ChartID()) + "_");
}

//+------------------------------------------------------------------+
//| Returns the period length (in seconds) for the current timeframe |
//+------------------------------------------------------------------+
int GetPeriodSeconds()
{
   int timeframe = Period();
   switch(timeframe)
   {
      case PERIOD_M1:  return 60;
      case PERIOD_M5:  return 300;
      case PERIOD_M15: return 900;
      case PERIOD_M30: return 1800;
      case PERIOD_H1:  return 3600;
      case PERIOD_H4:  return 14400;
      case PERIOD_D1:  return 86400;
      case PERIOD_W1:  return 604800;
      case PERIOD_MN1: return 2592000;
      default:         return 60;
   }
}

//+------------------------------------------------------------------+
//| Computes the number of bins needed for a given price range       |
//+------------------------------------------------------------------+
int CalculateNumBins(double low, double high, double pointValue)
{
   if(high <= low || BinSizePoints <= 0) return 1;
   double range = high - low;
   double binSizePrice = BinSizePoints * pointValue;
   int bins = (int)MathCeil(range / binSizePrice);
   return MathMax(1, bins);
}

//+------------------------------------------------------------------+
//| Computes clusters (tick counts) from an array of ticks           |
//+------------------------------------------------------------------+
void ComputeClusters(int &counts[], TickData &ticks[], int tickCount,
                     double candleLow, double candleHigh, int bins, double pointValue)
{
   ArrayResize(counts, bins);
   ArrayInitialize(counts, 0);

   if(bins <= 0 || tickCount <= 0) return;

   double binSizePrice = BinSizePoints * pointValue;
   if(binSizePrice <= 0) return;

   for(int i = 0; i < tickCount; i++)
   {
      double normalizedPrice = ticks[i].price - candleLow;
      int bin = (int)(normalizedPrice / binSizePrice);
      if(bin < 0) bin = 0;
      if(bin >= bins) bin = bins - 1;
      counts[bin]++;
   }
}

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   datetime times[];
   if(CopyTime(_Symbol, _Period, 0, 1, times) != 1)
   {
      Print("Failed to get current candle time.");
      return INIT_FAILED;
   }
   currentCandleTime = times[0];

   ArrayResize(ticksInCandle, 0);
   ArrayResize(closedClusters, 0);

   EventSetTimer(1);
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   string prefix = GetUniquePrefix();
   ObjectsDeleteAll(0, prefix);
   EventKillTimer();
}

//+------------------------------------------------------------------+
//| Timer event: Updates display at regular intervals                |
//+------------------------------------------------------------------+
void OnTimer()
{
   ClusterTicksAndDraw();
}

//+------------------------------------------------------------------+
//| OnTick: Collects ticks and manages candle transitions            |
//+------------------------------------------------------------------+
void OnTick()
{
   datetime newTimes[];
   if(CopyTime(_Symbol, _Period, 0, 1, newTimes) != 1) return;
   datetime newCandleTime = newTimes[0];

   if(newCandleTime != currentCandleTime)
   {
      datetime finishedCandleOpen = currentCandleTime;

      double highs[], lows[];
      if(CopyHigh(_Symbol, _Period, 1, 1, highs) != 1 ||
         CopyLow(_Symbol, _Period, 1, 1, lows) != 1)
      {
         double fallback = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         highs[0] = fallback;
         lows[0] = fallback;
      }

      double finishedHigh = highs[0];
      double finishedLow  = lows[0];
      if(finishedHigh < finishedLow)
      {
         double t = finishedHigh;
         finishedHigh = finishedLow;
         finishedLow = t;
      }

      double pointValue = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      int bins = CalculateNumBins(finishedLow, finishedHigh, pointValue);

      int counts[];
      int tickCount = ArraySize(ticksInCandle);
      ComputeClusters(counts, ticksInCandle, tickCount, finishedLow, finishedHigh, bins, pointValue);

      CandleCluster cc;
      cc.candleOpen = finishedCandleOpen;
      cc.candleLow = finishedLow;
      cc.candleHigh = finishedHigh;
      cc.numBins = bins;
      cc.totalTicks = tickCount;
      ArrayResize(cc.clusterCounts, bins);
      for(int i = 0; i < bins; i++)
         cc.clusterCounts[i] = counts[i];

      int n = ArraySize(closedClusters);
      ArrayResize(closedClusters, n + 1);
      closedClusters[n] = cc;

      ArrayResize(ticksInCandle, 0);
      currentCandleTime = newCandleTime;
   }

   TickData newTick;
   newTick.time  = TimeCurrent();
   newTick.price = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   int newIndex = ArraySize(ticksInCandle);
   ArrayResize(ticksInCandle, newIndex + 1);
   ticksInCandle[newIndex] = newTick;

   ClusterTicksAndDraw();
}

//+------------------------------------------------------------------+
//| ClusterTicksAndDraw: Draws volume profile as horizontal lines     |
//+------------------------------------------------------------------+
void ClusterTicksAndDraw()
{
   string prefix = GetUniquePrefix();
   double pointValue = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

   //--- Process closed candles
   for(int ci = 0; ci < ArraySize(closedClusters); ci++)
   {
      datetime candleOpen = closedClusters[ci].candleOpen;
      double candleLow = closedClusters[ci].candleLow;
      double candleHigh = closedClusters[ci].candleHigh;
      int bins = closedClusters[ci].numBins;
      int totalTicks = closedClusters[ci].totalTicks;

      int barIndex = iBarShift(_Symbol, _Period, candleOpen, false);
      if(barIndex == -1) continue;

      int periodSec = GetPeriodSeconds();
      
      // Центр текущей свечи
      datetime centerTime = candleOpen + periodSec / 2;
      
      // Центр следующей свечи
      datetime nextCenterTime = candleOpen + periodSec + periodSec / 2;
      
      // Максимальная ширина профиля (от центра до центра)
      int maxProfileWidth = periodSec; // В секундах

      // Найти глобальный максимум и индекс пика
      int globalMax = 0;
      int peakBinIndex = -1;
      for(int b = 0; b < bins; b++)
      {
         if(closedClusters[ci].clusterCounts[b] > globalMax)
         {
            globalMax = closedClusters[ci].clusterCounts[b];
            peakBinIndex = b;
         }
      }

      string baseName = prefix + "VP_" + IntegerToString(candleOpen);

      if(globalMax <= 0 || peakBinIndex == -1)
      {
         // Удалить все объекты для этой свечи
         for(int bin = 0; ; bin++)
         {
            string objName = baseName + "_" + IntegerToString(bin);
            if(ObjectFind(0, objName) < 0) break;
            ObjectDelete(0, objName);
         }
         continue;
      }

      if(ShowOnlyPeakForClosedCandles)
      {
         // Отобразить ТОЛЬКО точку контроля (POC) как оранжевую линию
         // Длина линии пропорциональна количеству тиков в этом бине
         string pocObjName = baseName + "_poc";
         double binCenter = candleLow + (peakBinIndex + 0.5) * BinSizePoints * pointValue;
         
         // Рассчитать длину линии пропорционально количеству тиков
         int tickCountInBin = closedClusters[ci].clusterCounts[peakBinIndex];
         double widthRatio = (double)tickCountInBin / (double)globalMax;
         int lineWidth = (int)(maxProfileWidth * widthRatio);
         
         datetime time1 = centerTime;
         datetime time2 = centerTime + lineWidth; // ← Пропорциональная длина

         if(ObjectFind(0, pocObjName) < 0)
         {
            if(!ObjectCreate(0, pocObjName, OBJ_TREND, 0, time1, binCenter, time2, binCenter))
               continue;
         }
         else
         {
            // Обновить существующую линию
            ObjectSetInteger(0, pocObjName, OBJPROP_TIME, 0, time1);
            ObjectSetDouble(0, pocObjName, OBJPROP_PRICE, 0, binCenter);
            ObjectSetInteger(0, pocObjName, OBJPROP_TIME, 1, time2);
            ObjectSetDouble(0, pocObjName, OBJPROP_PRICE, 1, binCenter);
         }

         ObjectSetInteger(0, pocObjName, OBJPROP_COLOR, clrOrange); // ← ОРАНЖЕВЫЙ цвет
         ObjectSetInteger(0, pocObjName, OBJPROP_WIDTH, 2);
         ObjectSetInteger(0, pocObjName, OBJPROP_RAY, false);

         // Удалить все другие объекты для этой свечи
         for(int bin = 0; bin < bins; bin++)
         {
            if(bin == peakBinIndex) continue;
            string otherObj = baseName + "_" + IntegerToString(bin);
            if(ObjectFind(0, otherObj) != -1)
               ObjectDelete(0, otherObj);
         }
         for(int bin = bins; ; bin++)
         {
            string staleObj = baseName + "_" + IntegerToString(bin);
            if(ObjectFind(0, staleObj) < 0) break;
            ObjectDelete(0, staleObj);
         }
      }
      else
      {
         // Полный профиль: все бины как линии с пропорциональной длиной
         for(int bin = 0; bin < bins; bin++)
         {
            int count = closedClusters[ci].clusterCounts[bin];
            if(count <= 0) continue;

            double binCenter = candleLow + (bin + 0.5) * BinSizePoints * pointValue;
            
            // Рассчитать длину линии пропорционально количеству тиков
            double widthRatio = (double)count / (double)globalMax;
            int lineWidth = (int)(maxProfileWidth * widthRatio);
            
            datetime time1 = centerTime;
            datetime time2 = centerTime + lineWidth; // ← Пропорциональная длина

            string objName = baseName + "_" + IntegerToString(bin);

            if(ObjectFind(0, objName) < 0)
            {
               if(!ObjectCreate(0, objName, OBJ_TREND, 0, time1, binCenter, time2, binCenter))
                  continue;
            }
            else
            {
               // Обновить существующую линию
               ObjectSetInteger(0, objName, OBJPROP_TIME, 0, time1);
               ObjectSetDouble(0, objName, OBJPROP_PRICE, 0, binCenter);
               ObjectSetInteger(0, objName, OBJPROP_TIME, 1, time2);
               ObjectSetDouble(0, objName, OBJPROP_PRICE, 1, binCenter);
            }

            color objColor = (count == globalMax) ? clrOrange : clrGray; // ← POC оранжевый
            ObjectSetInteger(0, objName, OBJPROP_COLOR, objColor);
            ObjectSetInteger(0, objName, OBJPROP_WIDTH, 2);
            ObjectSetInteger(0, objName, OBJPROP_RAY, false);
         }

         // Очистить устаревшие объекты
         for(int bin = bins; ; bin++)
         {
            string staleObj = baseName + "_" + IntegerToString(bin);
            if(ObjectFind(0, staleObj) < 0) break;
            ObjectDelete(0, staleObj);
         }
      }
   }

   //--- Process active candle (always full profile)
   datetime activeTimes[];
   double activeHighs[], activeLows[];
   if(CopyTime(_Symbol, _Period, 0, 1, activeTimes) != 1 ||
      CopyHigh(_Symbol, _Period, 0, 1, activeHighs) != 1 ||
      CopyLow(_Symbol, _Period, 0, 1, activeLows) != 1)
      return;

   datetime activeCandleOpen = activeTimes[0];
   double activeHigh = activeHighs[0];
   double activeLow  = activeLows[0];
   if(activeHigh < activeLow)
   {
      double t = activeHigh;
      activeHigh = activeLow;
      activeLow = t;
   }

   int activeBins = CalculateNumBins(activeLow, activeHigh, pointValue);
   int activeCounts[];
   ArrayResize(activeCounts, activeBins);
   ArrayInitialize(activeCounts, 0);

   int activeTickCount = ArraySize(ticksInCandle);
   ComputeClusters(activeCounts, ticksInCandle, activeTickCount, activeLow, activeHigh, activeBins, pointValue);

   int activeMax = 0;
   for(int b = 0; b < activeBins; b++)
   {
      if(activeCounts[b] > activeMax)
         activeMax = activeCounts[b];
   }

   int periodSecActive = GetPeriodSeconds();
   
   // Центр активной свечи
   datetime centerTimeActive = activeCandleOpen + periodSecActive / 2;
   
   // Центр следующей свечи
   datetime nextCenterTimeActive = activeCandleOpen + periodSecActive + periodSecActive / 2;
   
   // Максимальная ширина профиля для активной свечи
   int maxProfileWidthActive = periodSecActive;
   
   string baseNameActive = prefix + "VP_" + IntegerToString(activeCandleOpen);

   for(int bin = 0; bin < activeBins; bin++)
   {
      if(activeCounts[bin] <= 0) continue;

      double binCenter = activeLow + (bin + 0.5) * BinSizePoints * pointValue;
      
      // Рассчитать длину линии пропорционально количеству тиков
      double widthRatio = (double)activeCounts[bin] / (double)activeMax;
      int lineWidth = (int)(maxProfileWidthActive * widthRatio);
      
      datetime time1 = centerTimeActive;
      datetime time2 = centerTimeActive + lineWidth; // ← Пропорциональная длина

      string objName = baseNameActive + "_" + IntegerToString(bin);

      if(ObjectFind(0, objName) < 0)
      {
         if(!ObjectCreate(0, objName, OBJ_TREND, 0, time1, binCenter, time2, binCenter))
            continue;
      }
      else
      {
         // Обновить существующую линию
         ObjectSetInteger(0, objName, OBJPROP_TIME, 0, time1);
         ObjectSetDouble(0, objName, OBJPROP_PRICE, 0, binCenter);
         ObjectSetInteger(0, objName, OBJPROP_TIME, 1, time2);
         ObjectSetDouble(0, objName, OBJPROP_PRICE, 1, binCenter);
      }

      color objColor = (activeCounts[bin] == activeMax) ? clrLimeGreen : clrWhite;
      ObjectSetInteger(0, objName, OBJPROP_COLOR, objColor);
      ObjectSetInteger(0, objName, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, objName, OBJPROP_RAY, false);
   }

   // Очистить устаревшие объекты для активной свечи
   for(int bin = activeBins; ; bin++)
   {
      string staleObj = baseNameActive + "_" + IntegerToString(bin);
      if(ObjectFind(0, staleObj) < 0) break;
      ObjectDelete(0, staleObj);
   }
}
//+------------------------------------------------------------------+