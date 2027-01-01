using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

// Translates UI string literals in the memory of a freshly started game process.
// Nothing is written to the game folder.
public static class Ob3dPatcher
{
    public class Site
    {
        public int Lea;     // file offset of "lea reg,[rip+disp32]"
        public int Len;     // file offset of the imm32 holding the byte length
        public uint LeaRva;
        public uint LenRva;
        public string Text;
        public bool Menu;    // stored as a (pointer, length) struct field, the form menu buttons use
    }

    class Section { public uint Va, Raw, Size; public string Name; }

    static List<Section> Sections(byte[] d)
    {
        int pe = BitConverter.ToInt32(d, 0x3C);
        int count = BitConverter.ToUInt16(d, pe + 6);
        int opt = BitConverter.ToUInt16(d, pe + 20);
        var list = new List<Section>();
        for (int i = 0; i < count; i++)
        {
            int o = pe + 24 + opt + i * 40;
            list.Add(new Section {
                Name = Encoding.ASCII.GetString(d, o, 8).TrimEnd('\0'),
                Va = BitConverter.ToUInt32(d, o + 12),
                Size = BitConverter.ToUInt32(d, o + 16),
                Raw = BitConverter.ToUInt32(d, o + 20)
            });
        }
        return list;
    }

    // Length of ModRM + SIB + displacement starting at p.
    static int ModRmLength(byte[] d, int p)
    {
        int mod = d[p] >> 6, rm = d[p] & 7, n = 1;
        if (mod != 3 && rm == 4) n++;
        if (mod == 1) n += 1;
        else if (mod == 2 || (mod == 0 && rm == 5)) n += 4;
        return n;
    }

    // Returns the offset of the length immediate that belongs to the lea at i, or -1.
    static int FindLength(byte[] d, int i)
    {
        int p = i + 7;
        int reg = ((d[i] & 4) << 1) | ((d[i + 2] >> 3) & 7);

        // Struct field pair: mov [x], reg ; mov qword [x+8], imm32
        if ((d[p] == 0x48 || d[p] == 0x49 || d[p] == 0x4C || d[p] == 0x4D) && d[p + 1] == 0x89
            && (d[p + 2] >> 6) != 3)
        {
            int q = p + 2 + ModRmLength(d, p + 2);
            if ((d[q] == 0x48 || d[q] == 0x49) && d[q + 1] == 0xC7 && ((d[q + 2] >> 3) & 7) == 0
                && (d[q + 2] >> 6) != 3)
                return q + 2 + ModRmLength(d, q + 2);
        }

        // Call arguments (ptr, len) in (rdx, r8d) or (r8, r9d).
        // Same, with one more argument set up in between: lea rcx,[rbp+x] and the like.
        byte want = reg == 2 ? (byte)0xB8 : reg == 8 ? (byte)0xB9 : (byte)0;
        if (want != 0 && d[p] == 0x48 && d[p + 1] == 0x8D && (d[p + 2] >> 6) != 3)
        {
            int q = p + 2 + ModRmLength(d, p + 2);
            if (d[q] == 0x41 && d[q + 1] == want) return q + 2;
        }

        byte op;
        if (reg == 2) op = 0xB8;
        else if (reg == 8) op = 0xB9;
        else return -1;
        if (d[p] == 0x41 && d[p + 1] == op) return p + 2;
        if ((d[p] == 0x48 || d[p] == 0x49 || d[p] == 0x4C) && (d[p + 1] == 0x89 || d[p + 1] == 0x8B)
            && d[p + 3] == 0x41 && d[p + 4] == op) return p + 5;
        if (d[i - 6] == 0x41 && d[i - 5] == op) return i - 4;
        return -1;
    }

    public static List<Site> Scan(string exe)
    {
        byte[] d = File.ReadAllBytes(exe);
        var secs = Sections(d);
        Section text = secs.Find(s => s.Name == ".text");
        var utf8 = new UTF8Encoding(false, true);
        var found = new List<Site>();
        int end = (int)(text.Raw + text.Size) - 32;
        for (int i = (int)text.Raw + 8; i < end; i++)
        {
            if ((d[i] != 0x48 && d[i] != 0x4C) || d[i + 1] != 0x8D || (d[i + 2] & 0xC7) != 5) continue;
            int lenAt = FindLength(d, i);
            if (lenAt < 0) continue;
            int len = BitConverter.ToInt32(d, lenAt);
            if (len < 2 || len > 200) continue;
            long target = (long)text.Va + (i - text.Raw) + 7 + BitConverter.ToInt32(d, i + 3);
            Section sec = secs.Find(s => s.Name != ".text" && target >= s.Va && target + len <= s.Va + s.Size);
            if (sec == null) continue;
            int off = (int)(sec.Raw + (target - sec.Va));
            string str;
            try { str = utf8.GetString(d, off, len); } catch (ArgumentException) { continue; }
            bool printable = true;
            foreach (char c in str) if (c < ' ' && c != '\n') { printable = false; break; }
            if (!printable) continue;
            found.Add(new Site {
                Lea = i, Len = lenAt, Text = str,
                LeaRva = text.Va + (uint)(i - text.Raw),
                LenRva = text.Va + (uint)(lenAt - text.Raw),
                Menu = d[i + 8] == 0x89
            });
        }
        return found;
    }

    public static List<Ob3dBuilders.Site> ScanBuilt(string exe)
    {
        byte[] d = File.ReadAllBytes(exe);
        var secs = Sections(d);
        Section text = secs.Find(s => s.Name == ".text");
        return Ob3dBuilders.Scan(d, (int)text.Raw, (int)(text.Raw + text.Size), text.Va, rva =>
        {
            Section s = secs.Find(x => rva >= x.Va && rva + 16 <= x.Va + x.Size);
            return s == null ? -1 : (int)(s.Raw + (rva - s.Va));
        });
    }

    // Reserves a 64 KB block below the image, within rel32 reach of the code.
    static long AllocNear(IntPtr process, long image, uint protect)
    {
        for (long a = (image & ~0xFFFFL) - 0x100000; a > image - 0x60000000L; a -= 0x100000)
        {
            IntPtr block = VirtualAllocEx(process, new IntPtr(a), new IntPtr(0x10000), 0x3000, protect);
            if (block != IntPtr.Zero) return block.ToInt64();
        }
        throw new Exception("No free memory near the game image");
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct STARTUPINFO
    {
        public int cb; public string r1, desktop, title;
        public int x, y, cx, cy, xc, yc, fill, flags;
        public short show, r2; public IntPtr r3, stdin, stdout, stderr;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct PROCESS_INFORMATION { public IntPtr process, thread; public int pid, tid; }
    [StructLayout(LayoutKind.Sequential)]
    struct PROCESS_BASIC_INFORMATION { public IntPtr r0, peb, r1, r2, pid, r3; }

    [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern bool CreateProcess(string app, StringBuilder cmd, IntPtr pa, IntPtr ta, bool inherit,
        uint flags, IntPtr env, string cwd, ref STARTUPINFO si, out PROCESS_INFORMATION pi);
    [DllImport("ntdll")]
    static extern int NtQueryInformationProcess(IntPtr p, int cls, ref PROCESS_BASIC_INFORMATION i, int len, out int ret);
    [DllImport("kernel32", SetLastError = true)]
    static extern bool ReadProcessMemory(IntPtr p, IntPtr a, byte[] b, IntPtr n, out IntPtr done);
    [DllImport("kernel32", SetLastError = true)]
    static extern bool WriteProcessMemory(IntPtr p, IntPtr a, byte[] b, IntPtr n, out IntPtr done);
    [DllImport("kernel32", SetLastError = true)]
    static extern IntPtr VirtualAllocEx(IntPtr p, IntPtr a, IntPtr n, uint type, uint protect);
    [DllImport("kernel32", SetLastError = true)]
    static extern bool VirtualProtectEx(IntPtr p, IntPtr a, IntPtr n, uint protect, out uint old);
    [DllImport("kernel32")] static extern bool FlushInstructionCache(IntPtr p, IntPtr a, IntPtr n);
    [DllImport("kernel32")] static extern uint ResumeThread(IntPtr t);
    [DllImport("kernel32")] static extern bool TerminateProcess(IntPtr p, uint code);
    [DllImport("kernel32")] static extern bool CloseHandle(IntPtr h);

    static byte[] Read(IntPtr p, long a, int n)
    {
        var b = new byte[n]; IntPtr done;
        if (!ReadProcessMemory(p, new IntPtr(a), b, new IntPtr(n), out done)) throw new Win32Exception();
        return b;
    }

    static void Write(IntPtr p, long a, byte[] b)
    {
        uint old, tmp; IntPtr done;
        if (!VirtualProtectEx(p, new IntPtr(a), new IntPtr(b.Length), 0x40, out old)) throw new Win32Exception();
        if (!WriteProcessMemory(p, new IntPtr(a), b, new IntPtr(b.Length), out done)) throw new Win32Exception();
        VirtualProtectEx(p, new IntPtr(a), new IntPtr(b.Length), old, out tmp);
    }

    // Starts the game suspended, redirects the translated literals, resumes it.
    public static int Launch(string exe, Dictionary<string, string> words, List<string> log)
    {
        // "@Text" in the dictionary also replaces the label where it is passed straight to a function.
        var anyForm = new HashSet<string>();
        var plain = new Dictionary<string, string>();
        foreach (var w in words)
        {
            string key = w.Key.StartsWith("@") ? w.Key.Substring(1) : w.Key;
            if (key != w.Key) anyForm.Add(key);
            plain[key] = w.Value;
        }
        words = plain;
        var sites = Scan(exe).FindAll(s => words.ContainsKey(s.Text) && (s.Menu || anyForm.Contains(s.Text)));
        var si = new STARTUPINFO(); si.cb = Marshal.SizeOf(typeof(STARTUPINFO));
        PROCESS_INFORMATION pi;
        if (!CreateProcess(exe, new StringBuilder("\"" + exe + "\""), IntPtr.Zero, IntPtr.Zero, false,
                4 /* CREATE_SUSPENDED */, IntPtr.Zero, Path.GetDirectoryName(exe), ref si, out pi))
            throw new Win32Exception();
        bool resumed = false;
        try
        {
            var info = new PROCESS_BASIC_INFORMATION(); int ret;
            if (NtQueryInformationProcess(pi.process, 0, ref info, Marshal.SizeOf(info), out ret) != 0)
                throw new Exception("Cannot query the game process");
            long image = BitConverter.ToInt64(Read(pi.process, info.peb.ToInt64() + 0x10, 8), 0);

            long block = AllocNear(pi.process, image, 0x04);
            var where = new Dictionary<string, long>();
            long next = block;
            foreach (var s in sites)
            {
                byte[] bytes = Encoding.UTF8.GetBytes(words[s.Text]);
                long address;
                if (!where.TryGetValue(s.Text, out address))
                {
                    if (next + bytes.Length > block + 0x10000) throw new Exception("Dictionary too large");
                    Write(pi.process, next, bytes);
                    address = where[s.Text] = next;
                    next += bytes.Length;
                }
                long lea = image + s.LeaRva, len = image + s.LenRva;
                int disp = checked((int)(address - (lea + 7)));
                Write(pi.process, lea + 3, BitConverter.GetBytes(disp));
                Write(pi.process, len, BitConverter.GetBytes(bytes.Length));
                log.Add(string.Format("patched 0x{0:x} {1}", s.LeaRva, s.Text));
            }
            byte[] file = File.ReadAllBytes(exe);
            var secs = Sections(file);
            Section text = secs.Find(s => s.Name == ".text");
            long caves = AllocNear(pi.process, image, 0x40), cave = caves;
            var builtWords = new HashSet<string>();
            foreach (var s in ScanBuilt(exe))
            {
                string translation;
                if (!words.TryGetValue(s.Text, out translation)) continue;
                int original = Encoding.UTF8.GetByteCount(s.Text);
                // The original copy still runs first, so the buffer must not shrink.
                while (Encoding.UTF8.GetByteCount(translation) < original) translation += " ";
                byte[] bytes = Encoding.UTF8.GetBytes(translation);
                if (next + bytes.Length > block + 0x10000 || cave + 256 > caves + 0x10000)
                    throw new Exception("Dictionary too large");
                Write(pi.process, next, bytes);
                long copyAt = image + text.Va + (s.CopyStart - text.Raw);
                byte[] code = Ob3dBuilders.Cave(file, s, copyAt, cave, next, bytes.Length);
                Write(pi.process, cave, code);
                var jump = new byte[s.CopyEnd - s.CopyStart];
                for (int k = 0; k < jump.Length; k++) jump[k] = 0x90;
                jump[0] = 0xE9;
                Array.Copy(BitConverter.GetBytes(checked((int)(cave - (copyAt + 5)))), 0, jump, 1, 4);
                Write(pi.process, copyAt, jump);
                Write(pi.process, image + text.Va + (s.SizeImm - text.Raw), BitConverter.GetBytes(bytes.Length));
                foreach (int at in s.LenImms)
                    Write(pi.process, image + text.Va + (at - text.Raw), BitConverter.GetBytes(bytes.Length));
                next += bytes.Length;
                cave += (code.Length + 15) & ~15;
                builtWords.Add(s.Text);
                log.Add(string.Format("built   0x{0:x} {1}  cave {2:x} code {3:x} lens {4:x}/{5:x}", text.Va + (s.CopyStart - text.Raw), s.Text, cave - ((code.Length + 15) & ~15), copyAt, s.LenImms[0] - s.CopyEnd, s.LenImms[1] - s.CopyEnd));
            }
            FlushInstructionCache(pi.process, IntPtr.Zero, IntPtr.Zero);
            foreach (var w in words.Keys)
                if (!where.ContainsKey(w) && !builtWords.Contains(w)) log.Add("not found: " + w);
            ResumeThread(pi.thread);
            resumed = true;
            return pi.pid;
        }
        finally
        {
            // A half patched process must never run.
            if (!resumed) TerminateProcess(pi.process, 1);
            CloseHandle(pi.thread);
            CloseHandle(pi.process);
        }
    }
}
