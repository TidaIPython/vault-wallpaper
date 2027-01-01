using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;

namespace VaultWallpaper
{
    /// <summary>CPU, GPU and memory, in the form the page already knows from Lively.</summary>
    public class SystemInfo
    {
        [StructLayout(LayoutKind.Sequential)] class MemoryStatus { public uint length = 64, load; public ulong total, avail, a, b, c, d, e; }
        [DllImport("kernel32.dll")] static extern bool GlobalMemoryStatusEx([In, Out] MemoryStatus m);
        [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
        long idle0, all0; Dictionary<string, CounterSample> gpu0 = new Dictionary<string, CounterSample>(); bool gpuOff;

        /// <summary>A call for the page, with the figures since the last call. Takes a few milliseconds: not on the window's thread.</summary>
        public string Script()
        {
            GetSystemTimes(out long idle, out long kernel, out long user); long all = kernel + user;
            double? cpu = all0 > 0 && all > all0 ? 100.0 * (1 - (double)(idle - idle0) / (all - all0)) : (double?)null; idle0 = idle; all0 = all;
            var m = new MemoryStatus(); GlobalMemoryStatusEx(m); double? gpu = Gpu();
            string N(double? v) => v == null ? "null" : Math.Max(0, Math.Min(100, v.Value)).ToString("0.#", CultureInfo.InvariantCulture);
            return "window.livelySystemInformation&&livelySystemInformation({CurrentCpu:" + N(cpu) + ",CurrentGpu3D:" + N(gpu) + ",TotalRam:" + m.total / 1048576 + ",CurrentRamAvail:" + m.avail / 1048576 + "})";
        }
        double? Gpu()
        {
            if (gpuOff) return null;
            try
            {
                var data = new PerformanceCounterCategory("GPU Engine").ReadCategory()["Utilization Percentage"]; var now = new Dictionary<string, CounterSample>(); var sum = new Dictionary<string, double>();
                foreach (InstanceData i in data.Values)
                {
                    if (!i.InstanceName.EndsWith("engtype_3D", StringComparison.OrdinalIgnoreCase)) continue; now[i.InstanceName] = i.Sample;
                    if (!gpu0.TryGetValue(i.InstanceName, out CounterSample old)) continue;
                    string engine = Regex.Replace(i.InstanceName, @"^pid_\d+_", ""); sum.TryGetValue(engine, out double s); sum[engine] = s + CounterSample.Calculate(old, i.Sample);
                }
                gpu0 = now; return sum.Count == 0 ? (double?)null : sum.Values.Max();
            }
            catch (Exception e) { gpuOff = true; Log.Write("No GPU figures on this PC: " + e.Message); return null; }
        }
    }
}
