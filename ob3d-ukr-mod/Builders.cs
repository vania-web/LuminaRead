using System;
using System.Collections.Generic;
using System.Text;

// Finds labels the game assembles in code: allocate N bytes, copy the text into them with
// immediate or constant moves, store capacity and length.
public static class Ob3dBuilders
{
    public class Site
    {
        public int SizeImm;                          // imm32 of "mov edx, N" before the allocation
        public int CopyStart, CopyEnd;               // the instructions that fill the buffer
        public List<int> LenImms = new List<int>();  // imm32s holding N (capacity and length)
        public List<int> RipFixups = new List<int>(); // offsets (from CopyStart) of rip-relative disp32s
        public int Pointer;                          // register that holds the buffer address
        public string Text;
    }

    // rva2off maps an RVA to a file offset (or -1); off2rva is the reverse for .text.
    public static List<Site> Scan(byte[] d, int textStart, int textEnd, uint textVa, Func<long, int> rva2off)
    {
        var found = new List<Site>();
        var utf8 = new UTF8Encoding(false, true);
        for (int i = textStart; i < textEnd - 400; i++)
        {
            // mov edx,N ; xor ecx,ecx ; call alloc ; test rax,rax ; je fail
            if (d[i] != 0xBA || d[i + 5] != 0x31 || d[i + 6] != 0xC9 || d[i + 7] != 0xE8) continue;
            if (d[i + 12] != 0x48 || d[i + 13] != 0x85 || d[i + 14] != 0xC0) continue;
            int p;
            if (d[i + 15] == 0x0F && d[i + 16] == 0x84) p = i + 21;
            else if (d[i + 15] == 0x74) p = i + 17;
            else continue;
            int n = BitConverter.ToInt32(d, i + 1);
            if (n < 2 || n > 64) continue;

            var site = new Site { SizeImm = i + 1, CopyStart = p };
            var buffer = new byte[n];
            var written = new bool[n];
            if (!Simulate(d, ref p, textStart, textVa, rva2off, buffer, written, site)) continue;
            site.CopyEnd = p;
            if (site.CopyEnd - site.CopyStart < 5) continue;

            for (int q = p; q < p + 220 && site.LenImms.Count < 2; q++)
            {
                if (d[q] == 0xBA && d[q + 5] == 0x31 && d[q + 6] == 0xC9 && d[q + 7] == 0xE8) break; // next string
                if ((d[q] == 0x48 || d[q] == 0x49) && d[q + 1] == 0xC7 && ((d[q + 2] >> 3) & 7) == 0
                    && (d[q + 2] >> 6) != 3)
                {
                    int at = q + 2 + ModRmLength(d, q + 2);
                    if (BitConverter.ToInt32(d, at) == n) { site.LenImms.Add(at); q = at + 3; }
                }
            }
            if (site.LenImms.Count != 2) continue;
            try { site.Text = utf8.GetString(buffer); } catch (ArgumentException) { continue; }
            found.Add(site);
        }
        return found;
    }

    static int ModRmLength(byte[] d, int p)
    {
        int mod = d[p] >> 6, rm = d[p] & 7, n = 1;
        if (mod != 3 && rm == 4) n++;
        if (mod == 1) n += 1;
        else if (mod == 2 || (mod == 0 && rm == 5)) n += 4;
        return n;
    }

    // Runs the few instruction forms used to fill a string, until all bytes are written.
    static bool Simulate(byte[] d, ref int p, int textStart, uint textVa, Func<long, int> rva2off,
        byte[] buffer, bool[] written, Site site)
    {
        var regs = new Dictionary<int, byte[]>();
        var xmm = new Dictionary<int, byte[]>();
        var pointers = new List<int> { 0 };          // registers holding the buffer address (rax)
        for (int step = 0; step < 24; step++)
        {
            if (Array.TrueForAll(written, w => w)) return true;
            int q = p;
            bool op16 = false, rep = false;
            if (d[q] == 0x66) { op16 = true; q++; }
            if (d[q] == 0xF3) { rep = true; q++; }
            int rex = 0;
            if ((d[q] & 0xF0) == 0x40) rex = d[q++];
            bool w64 = (rex & 8) != 0;
            byte op = d[q++];

            if (op >= 0xB8 && op <= 0xBF && w64)      // movabs reg, imm64
            {
                var v = new byte[8]; Array.Copy(d, q, v, 0, 8);
                int r = (op - 0xB8) | ((rex & 1) << 3);
                regs[r] = v; pointers.Remove(r);
                p = q + 8; continue;
            }

            bool sse = op == 0x0F;
            if (sse) op = d[q++];
            int modrm = d[q];
            int mod = modrm >> 6;
            int reg = ((modrm >> 3) & 7) | ((rex & 4) << 1);
            int rm = (modrm & 7) | ((rex & 1) << 3);
            bool ripRelative = mod == 0 && (modrm & 7) == 5;
            int len = ModRmLength(d, q);
            int disp = 0, baseReg = rm;
            if ((modrm & 7) == 4 && mod != 3)
            {
                int sib = d[q + 1];
                if (((sib >> 3) & 7) != 4) return false;   // indexed addressing is not used here
                baseReg = (sib & 7) | ((rex & 1) << 3);
            }
            if (mod == 1) disp = (sbyte)d[q + len - 1];
            else if (mod == 2) disp = BitConverter.ToInt32(d, q + len - 4);

            bool sseLoad = sse && (op == 0x10 || (op == 0x6F && rep));
            bool sseStore = sse && (op == 0x11 || (op == 0x7F && rep));
            bool gprLoad = !sse && op == 0x8B && ripRelative;
            if (sseLoad || gprLoad)
            {
                if (!ripRelative) return false;
                int size = sseLoad ? 16 : (w64 ? 8 : 4);
                long target = (long)textVa + (q + 5 - textStart) + BitConverter.ToInt32(d, q + 1);
                int off = rva2off(target);
                if (off < 0) return false;
                var v = new byte[size]; Array.Copy(d, off, v, 0, size);
                if (sseLoad) xmm[reg] = v; else { regs[reg] = v; pointers.Remove(reg); }
                site.RipFixups.Add(q + 1 - site.CopyStart);
                p = q + 5; continue;
            }
            if (!sse && op == 0x89 && mod == 3)        // mov reg, reg
            {
                if (pointers.Contains(reg)) { if (!pointers.Contains(rm)) pointers.Add(rm); }
                else return false;
                p = q + 1; continue;
            }

            if (mod == 3 || ripRelative || !pointers.Contains(baseReg)) return false;
            byte[] data;
            int end = q + len;
            if (sseStore) { if (!xmm.TryGetValue(reg, out data)) return false; }
            else if (!sse && op == 0x89)
            {
                byte[] v;
                if (!regs.TryGetValue(reg, out v)) return false;
                int size = w64 ? 8 : (op16 ? 2 : 4);
                if (v.Length < size) return false;
                data = new byte[size]; Array.Copy(v, data, size);
            }
            else if (!sse && (op == 0xC7 || op == 0xC6) && ((modrm >> 3) & 7) == 0 && !w64)
            {
                int size = op == 0xC6 ? 1 : (op16 ? 2 : 4);
                data = new byte[size]; Array.Copy(d, end, data, 0, size);
                end += size;
            }
            else return false;
            if (disp < 0 || disp + data.Length > buffer.Length) return false;
            site.Pointer = baseReg;
            for (int k = 0; k < data.Length; k++) { buffer[disp + k] = data[k]; written[disp + k] = true; }
            p = end;
        }
        return Array.TrueForAll(written, w => w);
    }

    // Code for the cave: the original copy, then overwrite the buffer (rax) with the translation.
    public static byte[] Cave(byte[] d, Site site, long originalAddress, long caveAddress, long textAddress, int textLength)
    {
        var code = new List<byte>();
        int copyLength = site.CopyEnd - site.CopyStart;
        var copy = new byte[copyLength];
        Array.Copy(d, site.CopyStart, copy, 0, copyLength);
        foreach (int at in site.RipFixups)
        {
            int moved = checked((int)(BitConverter.ToInt32(copy, at) + originalAddress - caveAddress));
            Array.Copy(BitConverter.GetBytes(moved), 0, copy, at, 4);
        }
        code.AddRange(copy);
        code.AddRange(new byte[] { 0x9C, 0x56, 0x57, 0x51,                     // pushfq; push rsi,rdi,rcx
            (byte)(site.Pointer >= 8 ? 0x4C : 0x48), 0x89, (byte)(0xC7 | ((site.Pointer & 7) << 3)), // mov rdi, pointer
            0x48, 0xBE });                                                       // mov rsi,
        code.AddRange(BitConverter.GetBytes(textAddress));
        code.Add(0xB9);                                                                      // mov ecx,
        code.AddRange(BitConverter.GetBytes(textLength));
        code.AddRange(new byte[] { 0xF3, 0xA4, 0x59, 0x5F, 0x5E, 0x9D, 0xE9 });             // rep movsb; pops; jmp
        long back = originalAddress + copyLength;
        code.AddRange(BitConverter.GetBytes(checked((int)(back - (caveAddress + code.Count + 4)))));
        return code.ToArray();
    }
}
