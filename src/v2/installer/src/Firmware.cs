using System;
using System.IO;
using System.Text;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace IsoBoot {
    public static class Firmware {
        const string Global = "{8BE4DF61-93CA-11D2-AA0D-00E098032B8C}";
        [DllImport("kernel32.dll", SetLastError=true)] static extern bool GetFirmwareType(out uint type);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern uint GetFirmwareEnvironmentVariableEx(string name, string guid, byte[] value, uint size, out uint attributes);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool SetFirmwareEnvironmentVariableEx(string name, string guid, byte[] value, uint size, uint attributes);
        [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);
        [StructLayout(LayoutKind.Sequential)]
        struct FileHandleInfo {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Creation, Access, Write;
            public uint VolumeSerial, SizeHigh, SizeLow, NumberOfLinks, IndexHigh, IndexLow;
        }
        [DllImport("kernel32.dll", SetLastError=true)]
        static extern bool GetFileInformationByHandle(Microsoft.Win32.SafeHandles.SafeFileHandle handle, out FileHandleInfo info);
        public static uint FileLinkCount(string path) {
            // Read metadata only, and open the reparse point itself rather than following it.
            using(var h=CreateFile(path,0x80,7,IntPtr.Zero,3,0x00200000,IntPtr.Zero)) {
                if(h.IsInvalid) throw new Win32Exception();
                FileHandleInfo info;
                if(!GetFileInformationByHandle(h,out info)) throw new Win32Exception();
                if((info.Attributes & (0x400u | 0x10u))!=0) throw new InvalidDataException("Expected a normal engine file.");
                return info.NumberOfLinks;
            }
        }
        [DllImport("kernel32.dll", SetLastError=true)] static extern bool DeviceIoControl(Microsoft.Win32.SafeHandles.SafeFileHandle handle, uint control, IntPtr input, uint inputSize, byte[] output, uint outputSize, out uint returned, IntPtr overlapped);
        [DllImport("kernel32.dll", SetLastError=true)] static extern bool ReadFile(Microsoft.Win32.SafeHandles.SafeFileHandle handle, byte[] buffer, uint size, out uint read, IntPtr overlapped);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool GetVolumeInformation(string root, StringBuilder volume, uint volumeLength, out uint serial, out uint componentLength, out uint flags, StringBuilder fileSystem, uint fileSystemLength);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool GetDiskFreeSpaceEx(string root, out ulong available, out ulong total, out ulong free);
        [DllImport("kernel32.dll", SetLastError=true)] public static extern uint GetLogicalDrives();
        [DllImport("advapi32.dll", SetLastError=true)] static extern bool OpenProcessToken(IntPtr process, uint rights, out IntPtr token);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool LookupPrivilegeValue(string system, string name, out long luid);
        [StructLayout(LayoutKind.Sequential, Pack=4)] struct TokenPrivileges { public uint Count; public long Luid; public uint Attributes; }
        [DllImport("advapi32.dll", SetLastError=true)] static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref TokenPrivileges state, uint len, IntPtr previous, IntPtr returned);
        public static uint Type() { uint t; if(!GetFirmwareType(out t)) throw new Win32Exception(); return t; }
        public sealed class MountedVolume {
            public uint DiskNumber {get; set;}
            public long Offset {get; set;}
            public long ExtentLength {get; set;}
            public string FileSystem {get; set;}
            public ulong SizeRemaining {get; set;}
        }
        // Mountvol /S does not always publish a DriveLetter through MSFT_Partition.
        // Resolve the mounted volume directly, using read-only IOCTL_VOLUME_GET_VOLUME_DISK_EXTENTS.
        public static MountedVolume InspectMountedVolume(string drive) {
            if(drive==null || drive.Length!=2 || drive[1]!=':' || !Char.IsLetter(drive[0])) throw new ArgumentException("Drive letter required");
            var info=new MountedVolume();
            using(var h=CreateFile(@"\\.\"+drive,0,7,IntPtr.Zero,3,0,IntPtr.Zero)) {
                if(h.IsInvalid) throw new Win32Exception();
                byte[] b=new byte[4096]; uint n;
                if(!DeviceIoControl(h,0x00560000,IntPtr.Zero,0,b,(uint)b.Length,out n,IntPtr.Zero)) throw new Win32Exception();
                if(n<32 || BitConverter.ToUInt32(b,0)!=1) throw new InvalidDataException("Expected one disk extent for ESP");
                // DISK_EXTENT starts at byte 8, its two LARGE_INTEGER members are 8-byte aligned.
                info.DiskNumber=BitConverter.ToUInt32(b,8); info.Offset=BitConverter.ToInt64(b,16); info.ExtentLength=BitConverter.ToInt64(b,24);
            }
            string root=drive+@"\"; uint serial,max,flags;
            var fs=new StringBuilder(64);
            if(!GetVolumeInformation(root,null,0,out serial,out max,out flags,fs,(uint)fs.Capacity)) throw new Win32Exception();
            ulong available,total,free;
            if(!GetDiskFreeSpaceEx(root,out available,out total,out free)) throw new Win32Exception();
            info.FileSystem=fs.ToString(); info.SizeRemaining=available; return info;
        }
        // FSCTL_GET_NTFS_VOLUME_DATA exposes the same full 64-bit serial GRUB uses.
        public static string NtfsUuid(string drive) {
            if(drive==null || !System.Text.RegularExpressions.Regex.IsMatch(drive,@"^[A-Za-z]:$")) throw new ArgumentException("Drive letter required");
            using(var h=CreateFile(@"\\.\"+drive,0x80000000,7,IntPtr.Zero,3,0,IntPtr.Zero)) {
                if(h.IsInvalid) throw new Win32Exception();
                byte[] b=new byte[256]; uint n;
                if(DeviceIoControl(h,0x00090064,IntPtr.Zero,0,b,(uint)b.Length,out n,IntPtr.Zero) && n>=96) return BitConverter.ToUInt64(b,0).ToString("X16");
                // Read-only fallback: verify NTFS boot-sector layout before reading its serial.
                b=new byte[4096];
                if(!ReadFile(h,b,(uint)b.Length,out n,IntPtr.Zero)) throw new Win32Exception();
                if(n<512 || Encoding.ASCII.GetString(b,3,8)!="NTFS    " || b[510]!=0x55 || b[511]!=0xaa) throw new InvalidDataException("NTFS boot-sector identity unavailable");
                return BitConverter.ToUInt64(b,0x48).ToString("X16");
            }
        }
        public static void EnablePrivilege() {
            IntPtr h; if(!OpenProcessToken(GetCurrentProcess(), 0x28, out h)) throw new Win32Exception();
            try { long luid; if(!LookupPrivilegeValue(null,"SeSystemEnvironmentPrivilege",out luid)) throw new Win32Exception();
                TokenPrivileges tp = new TokenPrivileges { Count=1, Luid=luid, Attributes=2 };
                if(!AdjustTokenPrivileges(h,false,ref tp,0,IntPtr.Zero,IntPtr.Zero)) throw new Win32Exception();
                int err=Marshal.GetLastWin32Error(); if(err!=0) throw new Win32Exception(err);
            } finally { CloseHandle(h); }
        }
        // Null means a confirmed missing variable, never an access failure.
        public static byte[] Read(string name) {
            uint attr;
            return ReadVariable(name,out attr);
        }
        static byte[] ReadVariable(string name, out uint attr) {
            byte[] b=new byte[65536];
            uint n=GetFirmwareEnvironmentVariableEx(name,Global,b,(uint)b.Length,out attr);
            if(n==0) { int e=Marshal.GetLastWin32Error(); if(e==203) return null; throw new Win32Exception(e); }
            Array.Resize(ref b,(int)n); return b;
        }
        public static void Write(string name, byte[] b) {
            if(b==null || b.Length==0) throw new ArgumentException("Empty variable");
            if(!SetFirmwareEnvironmentVariableEx(name,Global,b,(uint)b.Length,7)) throw new Win32Exception();
        }
        // Windows/firmware may reject a size-zero delete when attributes are zero.
        // Keep the exact ordinary NV+BS+RT flags returned by the existing variable.
        // No authentication/append flags and no arbitrary firmware variables allowed.
        public static void DeleteOwnedBootOption(string name, byte[] expected) {
            if(name==null || !System.Text.RegularExpressions.Regex.IsMatch(name,@"^Boot[0-9A-F]{4}$") || expected==null || expected.Length==0)
                throw new ArgumentException("Expected owned Boot#### option");
            uint attr;
            byte[] current=ReadVariable(name,out attr);
            if(current==null) return;
            if(current.Length!=expected.Length) throw new InvalidDataException("Boot entry ownership changed");
            for(int i=0;i<current.Length;i++) if(current[i]!=expected[i]) throw new InvalidDataException("Boot entry ownership changed");
            if(attr!=7) throw new InvalidDataException("Unexpected EFI boot-option attributes: "+attr.ToString("X"));
            ushort id=Convert.ToUInt16(name.Substring(4),16);
            foreach(string reserved in new string[]{"BootCurrent","BootNext"}) {
                byte[] b=Read(reserved);
                if(b==null) continue;
                if(b.Length!=2) throw new InvalidDataException("Invalid "+reserved);
                if(BitConverter.ToUInt16(b,0)==id) throw new InvalidOperationException("Managed option is "+reserved+"; boot Windows directly before uninstall");
            }
            foreach(ushort entry in DecodeOrder(Read("BootOrder"))) if(entry==id) throw new InvalidOperationException("Managed entry remains in BootOrder");
            if(!SetFirmwareEnvironmentVariableEx(name,Global,null,0,attr)) {
                int error=Marshal.GetLastWin32Error();
                // Some firmware removes the entry despite reporting failure.
                if(Read(name)==null) return;
                throw new Win32Exception(error,"Delete "+name+" (attributes 0x"+attr.ToString("X")+") failed: "+new Win32Exception(error).Message);
            }
            if(Read(name)!=null) throw new InvalidDataException("Firmware deletion did not verify");
        }
        public static ushort[] DecodeOrder(byte[] b) {
            if(b==null || b.Length==0 || (b.Length%2)!=0) throw new InvalidDataException("Invalid BootOrder");
            ushort[] a=new ushort[b.Length/2]; for(int i=0;i<a.Length;i++) a[i]=BitConverter.ToUInt16(b,i*2); return a;
        }
        public static byte[] EncodeOrder(ushort[] a) {
            if(a==null || a.Length==0) throw new ArgumentException("Empty BootOrder forbidden");
            byte[] b=new byte[a.Length*2]; for(int i=0;i<a.Length;i++) Buffer.BlockCopy(BitConverter.GetBytes(a[i]),0,b,i*2,2); return b;
        }
        // EFI_LOAD_OPTION: active, GPT Hard Drive media device path, File Path, End Entire.
        public static byte[] BuildOption(string label, string path, uint partitionNumber, ulong startLba, ulong sizeLba, Guid partitionGuid) {
            if(partitionNumber==0 || sizeLba==0 || partitionGuid==Guid.Empty || !path.StartsWith("\\EFI\\",StringComparison.OrdinalIgnoreCase)) throw new ArgumentException("Invalid ESP identity/path");
            byte[] f=Encoding.Unicode.GetBytes(path+"\0");
            using(MemoryStream ms=new MemoryStream()) using(BinaryWriter w=new BinaryWriter(ms)) {
                w.Write((uint)1); w.Write((ushort)(42+4+f.Length+4)); w.Write(Encoding.Unicode.GetBytes(label+"\0"));
                w.Write((byte)4); w.Write((byte)1); w.Write((ushort)42); w.Write(partitionNumber); w.Write(startLba); w.Write(sizeLba); w.Write(partitionGuid.ToByteArray()); w.Write((byte)2); w.Write((byte)2);
                w.Write((byte)4); w.Write((byte)4); w.Write((ushort)(4+f.Length)); w.Write(f);
                w.Write((byte)0x7f); w.Write((byte)0xff); w.Write((ushort)4); return ms.ToArray();
            }
        }
    }
}
