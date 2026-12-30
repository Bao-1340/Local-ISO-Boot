using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.AccessControl;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace BaoNMT.BootLocalISO {
    static class Program {
        public const string Name = "LocalISO Boot";
        public const string Author = "BaoNMT";
        public const string Version = "1.0";
        public const string EngineHash = EngineInfo.Hash;
        public const string ImageHash = EngineInfo.ImageHash;
        static readonly string[,] Resources = new string[,] {
            {"engine.IsoBoot.ps1", "IsoBoot.ps1"}, {"engine.Common.ps1", "src\\Common.ps1"},
            {"engine.Firmware.cs", "src\\Firmware.cs"}, {"engine.grubfmx64.efi", "payload\\grubfmx64.efi"},
            {"engine.ventoy.img.gz", "payload\\ventoy.img"}
        };
        public static bool Admin() { using (WindowsIdentity id = WindowsIdentity.GetCurrent()) return new WindowsPrincipal(id).IsInRole(WindowsBuiltInRole.Administrator); }
        static string Hash(Stream stream) { using (SHA256 sha = SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", ""); }
        public static void ValidateResources() {
            Assembly a = Assembly.GetExecutingAssembly();
            for (int i=0; i<Resources.GetLength(0); i++) {
                using (Stream stream=a.GetManifestResourceStream(Resources[i,0])) {
                    if(stream==null || stream.Length==0) throw new InvalidDataException("Missing embedded resource: "+Resources[i,0]);
                    if(Resources[i,0]=="engine.grubfmx64.efi" && !String.Equals(Hash(stream),EngineHash,StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException("Embedded EFI SHA-256 mismatch.");
                    if(Resources[i,0]=="engine.ventoy.img.gz" && !String.Equals(Hash(stream),EngineInfo.CompressedHash,StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException("Embedded Ventoy archive SHA-256 mismatch.");
                }
            }
        }
        public static string Extract() {
            ValidateResources();
            string path=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"Temp","LocalISOBoot-"+Guid.NewGuid().ToString("N"));
            if(Directory.Exists(path)||File.Exists(path)) throw new IOException("Temporary path collision.");
            DirectorySecurity acl=new DirectorySecurity();
            acl.SetAccessRuleProtection(true,false);
            foreach(string sid in new[]{"S-1-5-18","S-1-5-32-544"}) {
                acl.AddAccessRule(new FileSystemAccessRule(new SecurityIdentifier(sid),FileSystemRights.FullControl,InheritanceFlags.ContainerInherit|InheritanceFlags.ObjectInherit,PropagationFlags.None,AccessControlType.Allow));
            }
            Directory.CreateDirectory(path,acl);
            return ExtractFiles(path);
        }
        static string ExtractFiles(string path) {
            try {
                Assembly a=Assembly.GetExecutingAssembly();
                for(int i=0;i<Resources.GetLength(0);i++) {
                    string file=Path.Combine(path,Resources[i,1]);
                    Directory.CreateDirectory(Path.GetDirectoryName(file));
                    using(Stream input=a.GetManifestResourceStream(Resources[i,0])) using(FileStream output=new FileStream(file,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {
                        if(Resources[i,0]=="engine.ventoy.img.gz") { using(GZipStream zipped=new GZipStream(input,CompressionMode.Decompress)) zipped.CopyTo(output); }
                        else input.CopyTo(output);
                    }
                }
                using(FileStream f=File.OpenRead(Path.Combine(path,"payload","grubfmx64.efi"))) if(Hash(f)!=EngineHash) throw new InvalidDataException("Extracted EFI SHA-256 mismatch.");
                using(FileStream f=File.OpenRead(Path.Combine(path,"payload","ventoy.img"))) if(f.Length!=101728768 || Hash(f)!=ImageHash) throw new InvalidDataException("Extracted Ventoy disk image SHA-256 mismatch.");
                return path;
            } catch { Clean(path); throw; }
        }
        public static ProcessStartInfo EngineStart(string path,string command) {
            string script=Path.Combine(path,"IsoBoot.ps1");
            string payload=Path.Combine(path,"payload","grubfmx64.efi");
            // Explicit absolute paths keep PowerShell 5.1 from resolving them in param defaults.
            string args="-NoProfile -NonInteractive -ExecutionPolicy Bypass -File \""+script+"\" "+command+" -Payload \""+payload+"\" -Sha256 "+EngineHash+" -Image \""+Path.Combine(path,"payload","ventoy.img")+"\" -ImageSha256 "+ImageHash;
            if(command=="Install") args+=" -ExperimentalVmOnly -Apply";
            if(command=="Uninstall") args+=" -Apply";
            string ps=Path.Combine(Environment.SystemDirectory,"WindowsPowerShell","v1.0","powershell.exe");
            return new ProcessStartInfo(ps,args){UseShellExecute=false,RedirectStandardOutput=true,RedirectStandardError=true,CreateNoWindow=true,WorkingDirectory=path};
        }
        static int BackendSelfTest() {
            string work=Path.Combine(Path.GetTempPath(),"LocalISOBoot-selftest-"+Guid.NewGuid().ToString("N"));
            try {
                ValidateResources(); Directory.CreateDirectory(work); ExtractFiles(work);
                using (Process p=new Process()) {
                    p.StartInfo=EngineStart(work,"SelfTest");
                    StringBuilder output=new StringBuilder(), errors=new StringBuilder();
                    p.OutputDataReceived+=(s,e)=>{if(e.Data!=null)output.AppendLine(e.Data);};
                    p.ErrorDataReceived+=(s,e)=>{if(e.Data!=null)errors.AppendLine(e.Data);};
                    if(!p.Start())return 3; p.BeginOutputReadLine(); p.BeginErrorReadLine(); p.WaitForExit();
                    string diagnostic=Environment.GetEnvironmentVariable("BAONMT_SELF_TEST_LOG");
                    if(!String.IsNullOrEmpty(diagnostic)) File.WriteAllText(diagnostic,"Exit: "+p.ExitCode+Environment.NewLine+output.ToString()+errors.ToString());
                    if(p.ExitCode!=0 || !output.ToString().Contains("BACKEND_SELF_TEST_PASS")) return 4;
                }
                return 0;
            } catch { return 2; }
            finally { try { if(Directory.Exists(work)) Clean(work); } catch {} }
        }
        public static void Clean(string path) {
            // Remove only the known, newly-created scratch files, never a recursive tree.
            for(int i=0;i<Resources.GetLength(0);i++) { string f=Path.Combine(path,Resources[i,1]); if(File.Exists(f)) File.Delete(f); }
            foreach(string dir in new[]{"src","payload"}) { string p=Path.Combine(path,dir); if(Directory.Exists(p)) Directory.Delete(p,false); }
            if(Directory.Exists(path)) Directory.Delete(path,false);
        }
        [STAThread] static int Main(string[] args) {
            if(args.Length==1 && args[0]=="--self-test") return BackendSelfTest();
            if(args.Length==2 && args[0]=="--layout-test") {
                Application.EnableVisualStyles(); Application.SetCompatibleTextRenderingDefault(false);
                return MainForm.LayoutTest(args[1]);
            }
            Application.EnableVisualStyles(); Application.SetCompatibleTextRenderingDefault(false);
            if(!Environment.Is64BitOperatingSystem) { MessageBox.Show("Windows x64 is required.",Name,MessageBoxButtons.OK,MessageBoxIcon.Error); return 1; }
            if(!Admin()) {
                try { Process.Start(new ProcessStartInfo(Application.ExecutablePath){Verb="runas",UseShellExecute=true,WorkingDirectory=Application.StartupPath}); }
                catch(Exception e) { MessageBox.Show("Administrator rights are required.\n"+e.Message,Name,MessageBoxButtons.OK,MessageBoxIcon.Warning); return 1; }
                return 0;
            }
            try { ValidateResources(); Application.Run(new MainForm()); return 0; }
            catch(Exception e) { MessageBox.Show(e.Message,Name,MessageBoxButtons.OK,MessageBoxIcon.Error); return 1; }
        }
    }

    sealed class MainForm : Form {
        readonly Color Navy=Color.FromArgb(23,34,54), Ink=Color.FromArgb(30,41,59), Muted=Color.FromArgb(100,116,139);
        readonly Color Green=Color.FromArgb(94,232,151), Red=Color.FromArgb(255,108,115), Amber=Color.FromArgb(255,207,112), Neutral=Color.FromArgb(207,218,232);
        readonly Button check, install, uninstall;
        readonly RichTextBox log;
        readonly Label status, logPathLabel;
        readonly string logFile;
        readonly object diskLogLock=new object();
        bool busy=false;
        bool fileLogging=true;
        public MainForm() : this(false) {}
        internal MainForm(bool renderOnly) {
            Text=Program.Name; Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath); ClientSize=new Size(930,630); MinimumSize=new Size(690,460); StartPosition=FormStartPosition.CenterScreen;
            Font=new Font("Segoe UI",10F); BackColor=Color.FromArgb(244,247,251); ForeColor=Ink; AutoScaleDimensions=new SizeF(96F,96F); AutoScaleMode=AutoScaleMode.Dpi;
            string logs=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"LocalISOBoot","Logs");
            logFile=Path.Combine(logs,"Session_"+DateTime.Now.ToString("yyyyMMdd_HHmmss")+"_"+Guid.NewGuid().ToString("N").Substring(0,6)+".log");
            if(renderOnly) fileLogging=false;
            else { try { Directory.CreateDirectory(logs); using(File.Create(logFile)) {} } catch { fileLogging=false; } }

            TableLayoutPanel layout=new TableLayoutPanel { Dock=DockStyle.Fill, ColumnCount=1, RowCount=5, Padding=new Padding(20,16,20,12), BackColor=BackColor };
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            Controls.Add(layout);

            TableLayoutPanel header=new TableLayoutPanel { AutoSize=true, AutoSizeMode=AutoSizeMode.GrowAndShrink, Dock=DockStyle.Top, ColumnCount=2, RowCount=2, BackColor=Navy, Margin=new Padding(0,0,0,14), Padding=new Padding(18,12,18,13) };
            header.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
            header.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            header.RowStyles.Add(new RowStyle(SizeType.AutoSize)); header.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            Label title=new Label { AutoSize=true, Text=Program.Name, Font=new Font("Segoe UI Semibold",23F), ForeColor=Color.White, Margin=new Padding(0,0,0,3) };
            Label subtitle=new Label { AutoSize=true, Text="UEFI local ISO boot  |  v"+Program.Version+"  |  by "+Program.Author, Font=new Font("Segoe UI",10F), ForeColor=Color.FromArgb(190,205,224), Margin=new Padding(0) };
            LinkLabel license=new LinkLabel { Text="Licenses", AutoSize=true, LinkColor=Color.FromArgb(190,220,250), ActiveLinkColor=Color.White, VisitedLinkColor=Color.FromArgb(190,220,250), Anchor=AnchorStyles.Right, Margin=new Padding(12,0,0,0) };
            license.LinkClicked+=(s,e)=>ShowLicenses();
            header.Controls.Add(title,0,0); header.Controls.Add(subtitle,0,1); header.Controls.Add(license,1,1); layout.Controls.Add(header,0,0);

            TableLayoutPanel actions=new TableLayoutPanel { Dock=DockStyle.Top, AutoSize=false, Height=48, ColumnCount=3, RowCount=1, Margin=new Padding(0,0,0,13) };
            actions.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,33.33F)); actions.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,33.33F)); actions.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,33.34F));
            actions.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            check=MakeButton("Check EFI",Color.FromArgb(37,99,235),Color.White,new Padding(0,0,8,0));
            install=MakeButton("Install",Color.FromArgb(22,128,71),Color.White,new Padding(4,0,4,0));
            uninstall=MakeButton("Uninstall",Color.FromArgb(167,42,55),Color.White,new Padding(8,0,0,0));
            actions.Controls.Add(check,0,0); actions.Controls.Add(install,1,0); actions.Controls.Add(uninstall,2,0); layout.Controls.Add(actions,0,1);
            check.Click+=async (s,e)=>await RunAction("Check");
            install.Click+=async (s,e)=>{
                if(MessageBox.Show("Install LocalISO Boot v"+Program.Version+"?\n\nThis adds a UEFI boot entry and stores the boot engine on the Windows volume. Back up your system and recovery media first. No repartitioning; Windows Boot Manager is preserved.\n\nEFI: about 12 MiB free. Windows: about 113 MiB free. Uninstall an earlier v5 installation first.", "Confirm installation",MessageBoxButtons.YesNo,MessageBoxIcon.Warning,MessageBoxDefaultButton.Button2)==DialogResult.Yes) await RunAction("Install");
            };
            uninstall.Click+=async (s,e)=>{
                if(MessageBox.Show("Remove the managed LocalISO Boot entry, EFI launcher and Ventoy image? Other boot entries and ISO files are preserved.", "Confirm uninstall",MessageBoxButtons.YesNo,MessageBoxIcon.Question,MessageBoxDefaultButton.Button2)==DialogResult.Yes) await RunAction("Uninstall");
            };

            TableLayoutPanel caption=new TableLayoutPanel { Dock=DockStyle.Top, AutoSize=true, AutoSizeMode=AutoSizeMode.GrowAndShrink, ColumnCount=2, RowCount=1, Margin=new Padding(0,0,0,6) };
            caption.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100)); caption.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            caption.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            caption.Controls.Add(new Label { Text="Debug log", AutoSize=true, Font=new Font("Segoe UI Semibold",12F), Anchor=AnchorStyles.Left, Margin=new Padding(0,0,8,0) },0,0);
            status=new Label { Text="READY", AutoSize=true, Font=new Font("Segoe UI Semibold",10F), ForeColor=Muted, Anchor=AnchorStyles.Right, Margin=new Padding(0) };
            caption.Controls.Add(status,1,0); layout.Controls.Add(caption,0,2);
            log=new RichTextBox { Dock=DockStyle.Fill, ReadOnly=true, DetectUrls=false, BackColor=Color.FromArgb(15,23,42), ForeColor=Neutral, BorderStyle=BorderStyle.FixedSingle, Font=new Font("Consolas",10F), WordWrap=true, HideSelection=false, ScrollBars=RichTextBoxScrollBars.Vertical, Margin=new Padding(0) };
            layout.Controls.Add(log,0,3);
            logPathLabel=new Label { Text=renderOnly?@"Log file: C:\Users\Example\AppData\Local\LocalISOBoot\Logs\Session_20261229_153000_123456.log":(fileLogging?"Log file: "+logFile:"Log file unavailable; on-screen logging only."), AutoSize=true, ForeColor=Muted, Font=new Font("Segoe UI",9F), Margin=new Padding(0,10,0,0), Anchor=AnchorStyles.Left|AnchorStyles.Right };
            layout.Controls.Add(logPathLabel,0,4);
            layout.SizeChanged+=(s,e)=>{int max=Math.Max(100,layout.ClientSize.Width-layout.Padding.Horizontal-4); if(logPathLabel.MaximumSize.Width!=max) logPathLabel.MaximumSize=new Size(max,0);};
            logPathLabel.MaximumSize=new Size(Math.Max(100,ClientSize.Width-layout.Padding.Horizontal-4),0);
            FormClosing+=(s,e)=>{ if(busy) { e.Cancel=true; MessageBox.Show("Wait for the EFI operation to finish before closing.",Program.Name,MessageBoxButtons.OK,MessageBoxIcon.Warning); } };
            Append("INFO",Program.Name+" v"+Program.Version+" | Administrator | x64",Neutral);
            Append("INFO","Engine: Ventoy 1.1.19 | validated development baseline 5.0.6",Neutral);
            Append("INFO","Author: "+Program.Author+" | UEFI x64",Neutral);
            Append("INFO","EFI SHA-256 validated: "+Program.EngineHash,Green);
            Append("INFO","Ventoy image SHA-256: "+Program.ImageHash,Green);
            Append("READY","Select Check EFI, Install or Uninstall.",Neutral);
        }
        void ShowLicenses() {
            using(Form f=new Form { Text="LocalISO Boot - Licenses", Icon=Icon, StartPosition=FormStartPosition.CenterParent, Size=new Size(760,590), MinimumSize=new Size(420,300) }) {
                TextBox t=new TextBox { Dock=DockStyle.Fill, Multiline=true, ReadOnly=true, WordWrap=true, ScrollBars=ScrollBars.Vertical, Font=new Font("Segoe UI",10F) };
                StringBuilder content=new StringBuilder();
                var names=new System.Collections.Generic.List<string>(new[]{"license.Copyright", "license.ThirdParty", "license.GPL"});
                var upstream=new System.Collections.Generic.List<string>();
                foreach(string resource in Assembly.GetExecutingAssembly().GetManifestResourceNames()) if(resource.StartsWith("license.upstream.",StringComparison.Ordinal)) upstream.Add(resource);
                upstream.Sort(StringComparer.Ordinal); names.AddRange(upstream);
                foreach(string name in names) {
                    if(name.StartsWith("license.upstream.",StringComparison.Ordinal)) content.AppendLine("===== "+name.Substring("license.upstream.".Length)+" =====");
                    using(Stream stream=Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
                    using(StreamReader reader=new StreamReader(stream)) content.AppendLine(reader.ReadToEnd()).AppendLine();
                }
                t.Text=content.ToString().Replace("\r\n","\n").Replace("\n",Environment.NewLine); f.Controls.Add(t); f.ShowDialog(this);
            }
        }
        internal static int LayoutTest(string destination) {
            Directory.CreateDirectory(destination);
            try {
                foreach(Size size in new[]{new Size(930,630),new Size(690,460)}) {
                    using(MainForm f=new MainForm(true)) {
                        f.StartPosition=FormStartPosition.Manual; f.Location=new Point(-10000,-10000); f.ShowInTaskbar=false; f.ClientSize=size; f.Show(); Application.DoEvents(); f.PerformLayout();
                        f.status.Text="UNINSTALL SUCCESS"; f.status.ForeColor=Color.FromArgb(22,128,71);
                        f.Append("OK","A long verification message must wrap without hiding the hash: "+Program.ImageHash, f.Green);
                        f.Append("ERROR","Example of an error message (layout test only).", f.Red);
                        f.PerformLayout(); Application.DoEvents();
                        using(Bitmap b=new Bitmap(f.Width,f.Height)) {
                            f.DrawToBitmap(b,new Rectangle(0,0,b.Width,b.Height));
                            b.Save(Path.Combine(destination,"layout-"+size.Width+".png"),System.Drawing.Imaging.ImageFormat.Png);
                        }
                        if(!f.log.WordWrap || f.log.TextLength==0 || f.log.Height<80 || f.check.Height<30 || f.install.Width<90 || f.uninstall.Width<90) throw new InvalidOperationException("Control layout too small.");
                        if(f.status.Height < f.status.PreferredHeight || f.logPathLabel.Height < f.logPathLabel.PreferredHeight) throw new InvalidOperationException("Text clipped.");
                    }
                }
                File.WriteAllText(Path.Combine(destination,"layout-test.txt"),"PASS: normal and compact window render.");
                return 0;
            } catch(Exception e) { File.WriteAllText(Path.Combine(destination,"layout-test.txt"),e.ToString()); return 1; }
        }
        Button MakeButton(string text,Color bg,Color fg,Padding margin) {
            Button b=new Button { Text=text, Dock=DockStyle.Fill, FlatStyle=FlatStyle.Flat, BackColor=bg, ForeColor=fg, Font=new Font("Segoe UI Semibold",11F), Cursor=Cursors.Hand, Margin=margin, MinimumSize=new Size(0,38), AutoSize=false, TabStop=true };
            b.FlatAppearance.BorderSize=0; return b;
        }
        void Append(string level,string message,Color color) {
            if(String.IsNullOrWhiteSpace(message)) return;
            string line=String.Format("{0:HH:mm:ss.fff}  [{1,-7}]  {2}",DateTime.Now,level,message);
            if(fileLogging) { lock(diskLogLock) { try { File.AppendAllText(logFile,line+Environment.NewLine,new UTF8Encoding(false)); } catch { fileLogging=false; } } }
            if(IsDisposed) return;
            if(InvokeRequired) { try { BeginInvoke((Action)(()=>AppendDisplay(line,color))); } catch(InvalidOperationException) {} }
            else AppendDisplay(line,color);
        }
        void AppendDisplay(string line,Color color) { if(IsDisposed)return; log.SelectionStart=log.TextLength; log.SelectionLength=0; log.SelectionColor=color; log.AppendText(line+Environment.NewLine); log.SelectionColor=Neutral; log.ScrollToCaret(); }
        void Output(string line,bool stderr) {
            if(String.IsNullOrWhiteSpace(line))return;
            if(stderr || line.IndexOf("ERROR:",StringComparison.OrdinalIgnoreCase)>=0 || line.IndexOf("failed",StringComparison.OrdinalIgnoreCase)>=0) Append("ERROR",line,Red);
            else if(line.IndexOf("WARNING",StringComparison.OrdinalIgnoreCase)>=0) Append("WARN",line,Amber);
            else if(line.IndexOf("passed",StringComparison.OrdinalIgnoreCase)>=0 || line.IndexOf("verified",StringComparison.OrdinalIgnoreCase)>=0 || line.StartsWith("Uninstalled",StringComparison.OrdinalIgnoreCase)) Append("OK",line,Green);
            else Append("DEBUG",line,Neutral);
        }
        async Task RunAction(string command) {
            if(busy)return; busy=true; check.Enabled=install.Enabled=uninstall.Enabled=false; status.Text="RUNNING "+command.ToUpperInvariant(); status.ForeColor=Color.FromArgb(37,99,235);
            Append("INFO","----- "+command+" -----",Neutral); Stopwatch clock=Stopwatch.StartNew(); string work=null;
            try {
                work=await Task.Run(()=>Program.Extract()); Append("DEBUG","Extracted verified engine to temporary protected directory.",Neutral);
                int code=await Task.Run(()=>RunEngine(work,command));
                if(code==0 && command=="Install") {
                    Append("INFO","Verifying the installed entry and EFI file...",Neutral);
                    code=await Task.Run(()=>RunEngine(work,"Status"));
                } else if(code==0 && command=="Check") {
                    string systemRoot=Environment.GetEnvironmentVariable("SystemDrive")+"\\";
                    string state=Path.Combine(systemRoot,"LocalISOBoot","state.json");
                    string oldState=Path.Combine(systemRoot,"BaoNMT_BootLocalISO_v5","state.json");
                    if(File.Exists(state)||File.Exists(oldState)) { Append("INFO","Existing installation detected; checking ownership and SHA-256.",Neutral); code=await Task.Run(()=>RunEngine(work,"Status")); }
                    else Append("INFO","No managed installation found.",Neutral);
                }
                if(code!=0) throw new InvalidOperationException("PowerShell exit code "+code+". Review errors above. Existing recovery state is preserved.");
                status.Text=command.ToUpperInvariant()+" SUCCESS"; status.ForeColor=Color.FromArgb(22,128,71);
                Append("SUCCESS",command+" completed successfully in "+clock.Elapsed.TotalSeconds.ToString("F1")+" s.",Green);
            } catch(Exception e) { status.Text=command.ToUpperInvariant()+" FAILED"; status.ForeColor=Color.FromArgb(183,46,60); Append("ERROR",e.Message,Red); }
            finally {
                if(work!=null) { try { Program.Clean(work); Append("DEBUG","Temporary engine files removed.",Neutral); } catch(Exception e) { Append("WARN","Temporary cleanup: "+e.Message,Amber); } }
                busy=false; check.Enabled=install.Enabled=uninstall.Enabled=true;
            }
        }
        int RunEngine(string path,string command) {
            using(Process p=new Process()) {
                p.StartInfo=Program.EngineStart(path,command);
                p.OutputDataReceived+=(s,e)=>Output(e.Data,false); p.ErrorDataReceived+=(s,e)=>Output(e.Data,true);
                if(!p.Start()) throw new InvalidOperationException("Could not start Windows PowerShell.");
                p.BeginOutputReadLine(); p.BeginErrorReadLine(); p.WaitForExit(); return p.ExitCode;
            }
        }
    }
}
