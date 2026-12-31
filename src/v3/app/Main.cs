using System;
using System.Diagnostics;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Threading;
using System.Drawing;
using System.Drawing.Drawing2D;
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
        public const string Version = "3.0.0";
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
        public static bool NeedsCarrier(string command) { return !new[]{"Probe","Check","Status","Diagnostics","History"}.Contains(command); }
        public static string Extract(string command) {
            ValidateResources();
            string path=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"Temp","LocalISOBoot-"+Guid.NewGuid().ToString("N"));
            if(Directory.Exists(path)||File.Exists(path)) throw new IOException("Temporary path collision.");
            DirectorySecurity acl=new DirectorySecurity();
            acl.SetAccessRuleProtection(true,false);
            foreach(string sid in new[]{"S-1-5-18","S-1-5-32-544"}) {
                acl.AddAccessRule(new FileSystemAccessRule(new SecurityIdentifier(sid),FileSystemRights.FullControl,InheritanceFlags.ContainerInherit|InheritanceFlags.ObjectInherit,PropagationFlags.None,AccessControlType.Allow));
            }
            Directory.CreateDirectory(path,acl);
            return ExtractFiles(path,NeedsCarrier(command));
        }
        static string ExtractFiles(string path,bool includeCarrier=true) {
            try {
                Assembly a=Assembly.GetExecutingAssembly();
                for(int i=0;i<Resources.GetLength(0);i++) {
                    if(!includeCarrier && Resources[i,0]=="engine.ventoy.img.gz") continue;
                    string file=Path.Combine(path,Resources[i,1]);
                    Directory.CreateDirectory(Path.GetDirectoryName(file));
                    using(Stream input=a.GetManifestResourceStream(Resources[i,0])) using(FileStream output=new FileStream(file,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {
                        if(Resources[i,0]=="engine.ventoy.img.gz") { using(GZipStream zipped=new GZipStream(input,CompressionMode.Decompress)) zipped.CopyTo(output); }
                        else input.CopyTo(output);
                    }
                }
                using(FileStream f=File.OpenRead(Path.Combine(path,"payload","grubfmx64.efi"))) if(Hash(f)!=EngineHash) throw new InvalidDataException("Extracted EFI SHA-256 mismatch.");
                if(includeCarrier) using(FileStream f=File.OpenRead(Path.Combine(path,"payload","ventoy.img"))) if(f.Length!=101728768 || Hash(f)!=ImageHash) throw new InvalidDataException("Extracted Ventoy disk image SHA-256 mismatch.");
                return path;
            } catch { Clean(path); throw; }
        }
        public static ProcessStartInfo EngineStart(string path,string command,string drive=null,string name=null) {
            string script=Path.Combine(path,"IsoBoot.ps1");
            string payload=Path.Combine(path,"payload","grubfmx64.efi");
            // Explicit absolute paths keep PowerShell 5.1 from resolving them in param defaults.
            string args="-NoProfile -NonInteractive -ExecutionPolicy Bypass -File \""+script+"\" "+command+" -Payload \""+payload+"\" -Sha256 "+EngineHash+" -Image \""+Path.Combine(path,"payload","ventoy.img")+"\" -ImageSha256 "+ImageHash;
            if(!String.IsNullOrEmpty(drive)) { if(!Regex.IsMatch(drive,"^[A-Za-z]:$")) throw new ArgumentException("Invalid engine drive."); args+=" -EngineDrive "+drive; }
            if(!NeedsCarrier(command)) args+=" -SkipCarrierExtraction";
            if(new[]{"Install","Upgrade","Rename"}.Contains(command) && !String.IsNullOrEmpty(name)) { if(!Regex.IsMatch(name,"^[A-Za-z0-9][A-Za-z0-9 ._-]{0,39}$")) throw new ArgumentException("Invalid boot name."); args+=" -BootName \""+name+"\""; }
            if(new[]{"Install","Upgrade","Repair","Uninstall","Move","Rename","BootNext","Backup","Restore"}.Contains(command)) args+=" -Apply";
            string ps=Path.Combine(Environment.SystemDirectory,"WindowsPowerShell","v1.0","powershell.exe");
            return new ProcessStartInfo(ps,args){UseShellExecute=false,RedirectStandardOutput=true,RedirectStandardError=true,CreateNoWindow=true,WorkingDirectory=path};
        }
        static int BackendSelfTest() {
            string work=Path.Combine(Path.GetTempPath(),"LocalISOBoot-selftest-"+Guid.NewGuid().ToString("N"));
            try {
                ValidateResources(); Directory.CreateDirectory(work); ExtractFiles(work,false);
                if(File.Exists(Path.Combine(work,"payload","ventoy.img")) || !EngineStart(work,"Check",null,"invalid!").Arguments.Contains(" -SkipCarrierExtraction") || !EngineStart(work,"Probe").Arguments.Contains(" -SkipCarrierExtraction") || EngineStart(work,"Probe").Arguments.Contains(" -Apply") || EngineStart(work,"Repair").Arguments.Contains(" -SkipCarrierExtraction")) throw new InvalidDataException("Carrier extraction routing failed.");
                Clean(work); Directory.CreateDirectory(work); ExtractFiles(work);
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
            if(args.Length>0) return RunCli(args);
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
        [DllImport("kernel32.dll",SetLastError=true)] static extern bool AttachConsole(uint p);
        public static string NewLog() {
            var folder=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"LocalISOBoot","Logs"); Directory.CreateDirectory(folder);
            return Path.Combine(folder,"v3_"+DateTime.Now.ToString("yyyyMMdd_HHmmss")+"_"+Guid.NewGuid().ToString("N").Substring(0,6)+".log");
        }
        static int RunCli(string[] args) {
            AttachConsole(0xffffffff); string work=null, logFile=null; object sync=new object();
            try {
                if(!Admin()) throw new InvalidOperationException("Run CLI as administrator.");
                var map=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase) {{"--check","Check"},{"--status","Status"},{"--install","Install"},{"--upgrade","Upgrade"},{"--repair","Repair"},{"--uninstall","Uninstall"},{"--move","Move"},{"--rename","Rename"},{"--boot-next","BootNext"},{"--backup","Backup"},{"--restore","Restore"},{"--diagnostics","Diagnostics"},{"--export-log","Diagnostics"},{"--history","History"}};
                if(args[0]=="--help") { Console.WriteLine(String.Join(" | ",map.Keys)+" [--drive D:] [--name LocalISO Boot] [--silent]"); return 0; }
                if(!map.ContainsKey(args[0])) throw new ArgumentException("Unknown option; see --help.");
                string drive=null,name=null; for(int i=1;i<args.Length;i++) { if(args[i]=="--silent") continue; if(args[i]=="--drive" && i+1<args.Length) drive=args[++i]; else if(args[i]=="--name" && i+1<args.Length) name=args[++i]; else throw new ArgumentException("Invalid CLI option: "+args[i]); }
                if(map[args[0]]=="Move" && drive==null) throw new ArgumentException("--move requires --drive D:");
                if(map[args[0]]=="Rename" && name==null) throw new ArgumentException("--rename requires --name");
                logFile=NewLog(); work=Extract(map[args[0]]);
                Action<string> output=line=>{if(line==null)return;lock(sync){Console.WriteLine(line);File.AppendAllText(logFile,line+Environment.NewLine);}};
                using(Process p=new Process()) {p.StartInfo=EngineStart(work,map[args[0]],drive,name);p.OutputDataReceived+=(a,b)=>output(b.Data);p.ErrorDataReceived+=(a,b)=>output(b.Data);p.Start();p.BeginOutputReadLine();p.BeginErrorReadLine();p.WaitForExit();output("Exit: "+p.ExitCode+" | Log: "+logFile);return p.ExitCode;}
            } catch(Exception e) {Console.Error.WriteLine(e.Message);if(logFile!=null)File.AppendAllText(logFile,e.ToString());return 1;}
            finally {if(work!=null)try{Clean(work);}catch{}}
        }
    }

    sealed partial class MainForm : Form {
        readonly Color Navy=Color.FromArgb(22,31,44), Ink=Color.FromArgb(232,234,237), Muted=Color.FromArgb(165,169,175), Surface=Color.FromArgb(47,48,50), CardSurface=Color.FromArgb(51,52,55), LineColor=Color.FromArgb(69,71,75), ButtonSurface=Color.FromArgb(55,56,59);
        readonly Color Green=Color.FromArgb(125,203,158), Red=Color.FromArgb(235,143,149), Amber=Color.FromArgb(213,186,126), Neutral=Color.FromArgb(197,207,220);
        readonly Color Blue=Color.FromArgb(55,56,59), Positive=Color.FromArgb(125,203,158), Danger=Color.FromArgb(235,143,149), BootAccent=Color.FromArgb(24,105,74);
        readonly TableLayoutPanel rootLayout; readonly RichTextBox log; readonly Label status, logPathLabel, pageTitle; readonly Panel content; readonly FlowLayoutPanel nav; readonly TableLayoutPanel logArea;
        readonly ComboBox drive=new ComboBox { DropDownStyle=ComboBoxStyle.DropDownList, Width=130 };
        readonly TextBox bootName=new TextBox { Text="LocalISO Boot",MaxLength=40,Width=220 };
        enum InstallState { Checking, Absent, Healthy, Attention }
        InstallState installState=InstallState.Checking;
        readonly Label overviewStatus=new Label { Dock=DockStyle.Fill,TextAlign=ContentAlignment.MiddleCenter,Font=new Font("Segoe UI Semibold",23F),Margin=new Padding(0) };
        readonly Label installHint=new Label { Dock=DockStyle.Fill,TextAlign=ContentAlignment.MiddleCenter,Font=new Font("Segoe UI",10F),Margin=new Padding(0) };
        readonly Label installEyebrow=new Label { Dock=DockStyle.Fill,TextAlign=ContentAlignment.MiddleCenter,Font=new Font("Segoe UI Semibold",9F),Margin=new Padding(0) };
        Panel installCard;
        Button rebootButton, rebootPlaceholder;
        string helpTopic="About";
        readonly Label firmwareCard=new Label {AutoSize=true,Text="Not checked",Font=new Font("Segoe UI Semibold",11F)}, secureCard=new Label {AutoSize=true,Text="Not checked",Font=new Font("Segoe UI Semibold",11F)}, spaceCard=new Label {AutoSize=true,Text="Not checked",Font=new Font("Segoe UI Semibold",11F)};
        readonly List<Control> commands=new List<Control>(); readonly List<Button> navButtons=new List<Button>();
        readonly Dictionary<Control,string> staticText=new Dictionary<Control,string>();
        bool vietnamese;
        Button languageButton;
        string operation="", phase="ready", secureState="Not checked", enginePath="";
        sealed class Activity { public DateTime Time; public string Level,En,Vi; public Color Color; }
        readonly List<Activity> activities=new List<Activity>();
        string L(string en){return Language.Translate(en,vietnamese);}
        string Bi(string en,string vi){return vietnamese?vi:en;}
        void LocalizeTree(Control root) {
            foreach(Control c in root.Controls) {
                if(c!=status && c!=pageTitle && c!=logPathLabel && c!=overviewStatus && c!=secureCard && c!=firmwareCard && c!=spaceCard && c!=installHint && c!=installEyebrow && c!=rebootButton && c!=rebootPlaceholder && c!=languageButton && (c is Label || c is Button)) {
                    string source;
                    if(!staticText.TryGetValue(c,out source)){source=c.Text;staticText[c]=source;}
                    c.Text=L(source);
                    if(c is DarkButton && ((DarkButton)c).Navigation==false && c.Dock==DockStyle.None) c.Width=Math.Max(c.Width,TextRenderer.MeasureText(c.Text,c.Font).Width+22);
                    c.Invalidate();
                }
                var grid=c as DataGridView;if(grid!=null)foreach(DataGridViewColumn col in grid.Columns)col.HeaderText=L(col.Name);
                LocalizeTree(c);
            }
        }
        void RefreshLanguage() {
            foreach(var c in staticText.Keys.Where(x=>x.IsDisposed).ToArray())staticText.Remove(c);
            languageButton.Text=vietnamese?"VI     EN":"EN     VI"; ((DarkButton)languageButton).VietnameseFirst=vietnamese; languageButton.Invalidate();
            LocalizeTree(this);pageTitle.Text=L(currentPage=="Overview"?"System overview":currentPage);
            UpdateStatus();UpdateLogLocation();
            secureCard.Text=L(secureState);if(firmwareCard.Text=="Not checked"||firmwareCard.Text==L("Not checked"))firmwareCard.Text=L("Not checked");if(spaceCard.Text=="Not checked"||spaceCard.Text==L("Not checked"))spaceCard.Text=L("Not checked");
            UpdateInstallState();
            log.Clear();foreach(var a in activities)DisplayActivity(a);PerformLayout();
        }
        void UpdateStatus(){status.Text=phase=="ready"?L("READY"):L(operation)+Bi(phase=="running"?" · Running":phase=="success"?" · Done":" · Failed",phase=="running"?" · Đang chạy":phase=="success"?" · Xong":" · Lỗi");}
        void UpdateLogLocation(){logPathLabel.Text=fileLogging||renderOnly?L("Details saved locally."):L("Details could not be saved.");}
        readonly object diskLogLock=new object(); readonly string logFile; bool busy, fileLogging=true, renderOnly;
        string currentPage="Overview";
        bool CanReboot { get { return installState==InstallState.Healthy && !busy; } }
        static InstallState ClassifyStatus(int exitCode,string marker) {
            if(exitCode!=0)return InstallState.Attention;
            if(marker=="HEALTHY")return InstallState.Healthy;
            if(marker=="ABSENT"||marker=="READY")return InstallState.Absent;
            return InstallState.Attention;
        }
        void SetInstallState(InstallState state) {installState=state;if(state!=InstallState.Healthy)enginePath="";UpdateInstallState();}
        void UpdateInstallState() {
            bool healthy=installState==InstallState.Healthy, absent=installState==InstallState.Absent, checking=installState==InstallState.Checking;
            Color accent=healthy?Color.FromArgb(148,237,180):absent?Color.FromArgb(255,170,178):checking?Color.FromArgb(150,201,250):Color.FromArgb(255,206,119);
            Color back=healthy?Color.FromArgb(28,79,58):absent?Color.FromArgb(92,43,52):checking?Color.FromArgb(35,61,88):Color.FromArgb(91,66,34);
            overviewStatus.Text=L(healthy?"INSTALLED":absent?"NOT INSTALLED":checking?"CHECKING INSTALLATION":"NEEDS ATTENTION");
            installEyebrow.Text=L("INSTALLATION STATUS");
            installHint.Text=healthy?(String.IsNullOrEmpty(enginePath)?L("Boot entry and engine verified."):L("Boot entry and engine verified.")+"  •  "+Path.GetPathRoot(enginePath)):absent?L("Install LocalISO Boot to enable restart."):checking?L("Verifying EFI entry and boot engine..."):L("Run Check EFI or Repair before rebooting.");
            foreach(var label in new[]{overviewStatus,installHint,installEyebrow}){label.ForeColor=accent;label.BackColor=back;}
            if(installCard!=null&&!installCard.IsDisposed)installCard.BackColor=back;
            if(rebootButton!=null&&!rebootButton.IsDisposed){rebootButton.Visible=CanReboot;rebootButton.Enabled=CanReboot;rebootButton.Text=L("Boot to Local ISO Boot Menu");}
            if(rebootPlaceholder!=null&&!rebootPlaceholder.IsDisposed){rebootPlaceholder.Visible=!CanReboot;rebootPlaceholder.Enabled=false;rebootPlaceholder.Text=L(absent?"Install LocalISO Boot first":checking||busy?"Checking installation...":"Verify installation first");}
            SizeOverviewLog();
        }
        public MainForm():this(false){}
        internal MainForm(bool preview) {
            renderOnly=preview; Text=Program.Name+" v"+Program.Version; Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            ClientSize=new Size(1040,800); MinimumSize=new Size(800,620); StartPosition=FormStartPosition.CenterScreen;
            Font=new Font("Segoe UI",10F); BackColor=Surface; ForeColor=Ink; AutoScaleDimensions=new SizeF(96F,96F); AutoScaleMode=AutoScaleMode.Dpi;
            if(preview){fileLogging=false;logFile="";} else try{logFile=Program.NewLog();using(File.Create(logFile)){} }catch{fileLogging=false;logFile="";}
            var root=rootLayout=new TableLayoutPanel {Dock=DockStyle.Fill,ColumnCount=2,RowCount=3,Padding=new Padding(14),BackColor=Surface};
            root.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,165));root.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
            root.RowStyles.Add(new RowStyle(SizeType.Absolute,112));root.RowStyles.Add(new RowStyle(SizeType.Percent,70));root.RowStyles.Add(new RowStyle(SizeType.Percent,30));Controls.Add(root);
            var header=new TableLayoutPanel {Dock=DockStyle.Fill,ColumnCount=3,RowCount=2,BackColor=Navy,Padding=new Padding(16,8,16,8),Margin=new Padding(0,0,0,8)};
            header.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,46));header.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));header.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));header.RowStyles.Add(new RowStyle(SizeType.Percent,56));header.RowStyles.Add(new RowStyle(SizeType.Percent,44));
            var mark=new Panel{Width=38,Height=38,Anchor=AnchorStyles.Left,BackColor=Navy,Margin=new Padding(0,0,5,0)};mark.Paint+=(a,e)=>{e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;using(var pen=new Pen(Color.FromArgb(112,164,210),2.6f)){var r=new Rectangle(3,3,30,30);e.Graphics.DrawEllipse(pen,r);e.Graphics.DrawEllipse(pen,15,15,6,6);e.Graphics.DrawArc(pen,9,9,18,18,210,80);e.Graphics.DrawArc(pen,9,9,18,18,30,66);}};header.Controls.Add(mark,0,0);header.SetRowSpan(mark,2);
            header.Controls.Add(new Label{Text="LocalISO Boot",Font=new Font("Segoe UI Semibold",21F),ForeColor=Ink,AutoSize=true,Anchor=AnchorStyles.Left,Margin=new Padding(0)},1,0);
            header.Controls.Add(new Label{Text="v"+Program.Version+"  ·  BaoNMT",AutoSize=true,ForeColor=Color.FromArgb(190,205,224),Anchor=AnchorStyles.Left,Margin=new Padding(0)},1,1);
            status=new Label{Text="READY",ForeColor=Color.FromArgb(190,205,224),AutoSize=true,Font=new Font("Segoe UI Semibold",11F),Anchor=AnchorStyles.Right};header.Controls.Add(status,2,0);
            var headerActions=new FlowLayoutPanel{AutoSize=true,WrapContents=false,Anchor=AnchorStyles.Right,Margin=new Padding(0),Padding=new Padding(0),BackColor=Navy};languageButton=ButtonFor("EN     VI",ButtonSurface,Ink);((DarkButton)languageButton).LanguageFlags=true;languageButton.Width=138;languageButton.Height=30;languageButton.Margin=new Padding(0);languageButton.Click+=(a,b)=>{vietnamese=!vietnamese;RefreshLanguage();};headerActions.Controls.Add(languageButton);header.Controls.Add(headerActions,2,1);RoundRegion(header,11);
            root.Controls.Add(header,0,0);root.SetColumnSpan(header,2);
            nav=new FlowLayoutPanel{Dock=DockStyle.Fill,FlowDirection=FlowDirection.TopDown,WrapContents=false,Padding=new Padding(8),BackColor=Surface,Margin=new Padding(0,0,12,10)};root.Controls.Add(nav,0,1);root.SetRowSpan(nav,2);
            foreach(string name in new[]{"Overview","Firmware","Settings","Help"}) {var b=ButtonFor(name,Surface,Ink);b.Width=143;b.Height=40;((DarkButton)b).Navigation=true;b.TextAlign=ContentAlignment.MiddleLeft;b.Padding=new Padding(8,0,0,0);b.Tag=name;navButtons.Add(b);nav.Controls.Add(b);b.Click+=(a,e)=>ShowPage((string)((Button)a).Tag);}
            var body=new TableLayoutPanel{Dock=DockStyle.Fill,ColumnCount=1,RowCount=2,Margin=new Padding(0,0,0,10),BackColor=Surface,Padding=new Padding(4,2,8,5)};
            body.RowStyles.Add(new RowStyle(SizeType.AutoSize));body.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            pageTitle=new Label{AutoSize=true,Font=new Font("Segoe UI Semibold",16F),Margin=new Padding(0,0,0,8)};body.Controls.Add(pageTitle,0,0);
            content=new Panel{Dock=DockStyle.Fill,AutoScroll=true};content.HandleCreated+=(a,e)=>ApplyDarkTheme(content);body.Controls.Add(content,0,1);root.Controls.Add(body,1,1);
            logArea=new TableLayoutPanel{Dock=DockStyle.Fill,ColumnCount=1,RowCount=3,Margin=new Padding(0)};logArea.RowStyles.Add(new RowStyle(SizeType.AutoSize));logArea.RowStyles.Add(new RowStyle(SizeType.Percent,100));logArea.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            var logHeader=new FlowLayoutPanel{Dock=DockStyle.Top,AutoSize=true,Margin=new Padding(0),WrapContents=true};logHeader.Controls.Add(new Label{Text="Activity log",AutoSize=true,Font=new Font("Segoe UI Semibold",12F),Margin=new Padding(0,7,14,0)});
            var exp=ButtonFor("Export details",ButtonSurface,Ink);exp.Width=145;exp.Height=32;exp.Click+=(a,e)=>ExportLog();logHeader.Controls.Add(exp);logArea.Controls.Add(logHeader,0,0);
            log=new RichTextBox{Dock=DockStyle.Fill,ReadOnly=true,DetectUrls=false,BackColor=Color.FromArgb(19,28,41),ForeColor=Neutral,BorderStyle=BorderStyle.None,Font=new Font("Segoe UI",10F),WordWrap=true,HideSelection=false,ScrollBars=RichTextBoxScrollBars.Vertical,Margin=new Padding(0,3,0,3)};var logSurface=new Panel{Dock=DockStyle.Fill,BackColor=log.BackColor,Margin=new Padding(0,3,0,3)};logSurface.Padding=new Padding(10,8,10,8);RoundRegion(logSurface,8);logSurface.Controls.Add(log);logArea.Controls.Add(logSurface,0,1);
            logPathLabel=new Label{Text=preview?"Log file: LocalAppData / LocalISOBoot / Logs":(fileLogging?"Log file: "+logFile:"On-screen log only"),AutoSize=true,Font=new Font("Segoe UI",9F),ForeColor=Muted,Margin=new Padding(0,4,0,0),MaximumSize=new Size(780,0)};logArea.Controls.Add(logPathLabel,0,2);root.Controls.Add(logArea,1,2);
            logArea.SizeChanged+=(a,e)=>{logPathLabel.MaximumSize=new Size(Math.Max(100,logArea.Width-8),0);};
            // Native combo box: use system contrast for both selection and dropdown list.
            drive.DrawMode=DrawMode.Normal;drive.FlatStyle=FlatStyle.Standard;drive.BackColor=SystemColors.Window;drive.ForeColor=SystemColors.WindowText;
            log.HandleCreated+=(a,e)=>ApplyDarkTheme(log);bootName.HandleCreated+=(a,e)=>ApplyDarkTheme(bootName);bootName.BackColor=CardSurface;bootName.ForeColor=Ink;bootName.BorderStyle=BorderStyle.FixedSingle;
            HandleCreated+=(a,e)=>{try{int dark=1;if(DwmSetWindowAttribute(Handle,20,ref dark,4)!=0)DwmSetWindowAttribute(Handle,19,ref dark,4);}catch{}};
            root.SizeChanged+=(a,e)=>SizeOverviewLog();RefreshDrives();ShowPage("Overview");
            FormClosing+=(a,e)=>{if(busy){e.Cancel=true;MessageBox.Show(L("Wait for the EFI operation to finish."),Program.Name,MessageBoxButtons.OK,MessageBoxIcon.Warning);}};
            Record("INFO","Welcome to LocalISO Boot. Checking installation status.","Chào mừng đến LocalISO Boot. Đang kiểm tra trạng thái cài đặt.",Neutral);
            if(!preview)Shown+=async (a,e)=>await RunAction("Probe");
            RefreshLanguage();
        }
        [DllImport("uxtheme.dll",CharSet=CharSet.Unicode)] static extern int SetWindowTheme(IntPtr hwnd,string name,string ids);
        static void ApplyDarkTheme(Control c){try{SetWindowTheme(c.Handle,"DarkMode_Explorer",null);}catch{}}
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd,int attr,ref int value,int size);
        static GraphicsPath Rounded(Rectangle rect,int radius) {var p=new GraphicsPath();int d=Math.Min(radius*2,Math.Min(rect.Width,rect.Height));if(d<2){p.AddRectangle(rect);return p;}p.AddArc(rect.X,rect.Y,d,d,180,90);p.AddArc(rect.Right-d,rect.Y,d,d,270,90);p.AddArc(rect.Right-d,rect.Bottom-d,d,d,0,90);p.AddArc(rect.X,rect.Bottom-d,d,d,90,90);p.CloseFigure();return p;}
        static void RoundRegion(Control c,int radius) {Action apply=()=>{if(c.Width<2||c.Height<2)return;using(var p=Rounded(new Rectangle(0,0,c.Width,c.Height),radius)){var old=c.Region;c.Region=new Region(p);if(old!=null)old.Dispose();}};c.SizeChanged+=(a,e)=>apply();apply();}
        sealed class DarkButton : Button {
            bool hover,pressed; public bool Navigation,Selected,LanguageFlags,VietnameseFirst;
            protected override void OnMouseEnter(EventArgs e){hover=true;Invalidate();base.OnMouseEnter(e);}protected override void OnMouseLeave(EventArgs e){hover=pressed=false;Invalidate();base.OnMouseLeave(e);}protected override void OnMouseDown(MouseEventArgs e){pressed=true;Invalidate();base.OnMouseDown(e);}protected override void OnMouseUp(MouseEventArgs e){pressed=false;Invalidate();base.OnMouseUp(e);}
            protected override void OnPaint(PaintEventArgs e){e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;using(var bg=new SolidBrush(Parent==null?BackColor:Parent.BackColor))e.Graphics.FillRectangle(bg,ClientRectangle);
                Color fill=BackColor;if(!Enabled)fill=Color.FromArgb(48,49,51);else if(pressed)fill=ControlPaint.Dark(fill,.08f);else if(hover)fill=Color.FromArgb(Math.Min(255,fill.R+9),Math.Min(255,fill.G+9),Math.Min(255,fill.B+9));
                var r=new Rectangle(1,1,Math.Max(1,Width-3),Math.Max(1,Height-3));using(var path=Rounded(r,7))using(var brush=new SolidBrush(fill))using(var pen=new Pen(Focused&&ShowFocusCues?Color.FromArgb(130,158,182):Color.FromArgb(74,76,80),1)){e.Graphics.FillPath(brush,path);if(!Navigation||Selected)e.Graphics.DrawPath(pen,path);}
                if(Navigation&&Selected){using(var b=new SolidBrush(Color.FromArgb(116,163,203)))e.Graphics.FillRectangle(b,1,8,3,Math.Max(1,Height-16));}
                if(LanguageFlags){
                    int half=Width/2, w=Math.Min(22,half/3), h=Math.Max(12,w*2/3), y=(Height-h)/2;
                    for(int i=0;i<2;i++){bool vi=i==0?VietnameseFirst:!VietnameseFirst;int x=i*half+7;
                        DrawFlag(e.Graphics,new Rectangle(x,y,w,h),vi);
                        TextRenderer.DrawText(e.Graphics,vi?"VI":"EN",Font,new Rectangle(x+w+4,2,half-w-12,Height-4),ForeColor,TextFormatFlags.VerticalCenter|TextFormatFlags.Left|TextFormatFlags.NoPrefix);
                    }
                    using(var pen=new Pen(Color.FromArgb(110,120,130)))e.Graphics.DrawLine(pen,half,7,half,Height-7);
                }else{
                    var textRect=new Rectangle(Navigation?14:5,2,Math.Max(1,Width-(Navigation?20:10)),Height-4);TextRenderer.DrawText(e.Graphics,Text,Font,textRect,Enabled?ForeColor:Color.FromArgb(164,168,174),TextFormatFlags.SingleLine|TextFormatFlags.VerticalCenter|TextFormatFlags.NoPrefix|TextFormatFlags.EndEllipsis|(Navigation?TextFormatFlags.Left:TextFormatFlags.HorizontalCenter));
                }}
            static void DrawFlag(Graphics g,Rectangle r,bool vi){
                var state=g.Save();g.SetClip(r);
                using(var b=new SolidBrush(vi?Color.FromArgb(218,37,29):Color.FromArgb(29,52,100)))g.FillRectangle(b,r);
                if(vi){var points=new PointF[10];float radius=r.Height*.37f;for(int i=0;i<10;i++){double a=-Math.PI/2+i*Math.PI/5;float q=i%2==0?radius:radius*.40f;points[i]=new PointF(r.X+r.Width/2f+(float)Math.Cos(a)*q,r.Y+r.Height/2f+(float)Math.Sin(a)*q);}using(var b=new SolidBrush(Color.Gold))g.FillPolygon(b,points);}
                else {using(var p=new Pen(Color.White,Math.Max(3,r.Height*.22f))){g.DrawLine(p,r.Left,r.Top,r.Right,r.Bottom);g.DrawLine(p,r.Left,r.Bottom,r.Right,r.Top);}using(var p=new Pen(Color.FromArgb(198,36,49),Math.Max(1,r.Height*.08f))){g.DrawLine(p,r.Left,r.Top,r.Right,r.Bottom);g.DrawLine(p,r.Left,r.Bottom,r.Right,r.Top);}using(var p=new Pen(Color.White,r.Height*.32f)){g.DrawLine(p,r.Left,r.Top+r.Height/2,r.Right,r.Top+r.Height/2);g.DrawLine(p,r.Left+r.Width/2,r.Top,r.Left+r.Width/2,r.Bottom);}using(var p=new Pen(Color.FromArgb(198,36,49),r.Height*.17f)){g.DrawLine(p,r.Left,r.Top+r.Height/2,r.Right,r.Top+r.Height/2);g.DrawLine(p,r.Left+r.Width/2,r.Top,r.Left+r.Width/2,r.Bottom);}}
                g.Restore(state);
            }
        }
        Button ButtonFor(string text,Color background,Color foreground) {var b=new DarkButton{Text=text,Font=new Font("Segoe UI Semibold",10F),BackColor=background,ForeColor=foreground,FlatStyle=FlatStyle.Flat,Height=42,Width=148,Cursor=Cursors.Hand,UseMnemonic=false,Margin=new Padding(0,0,8,6)};b.FlatAppearance.BorderSize=0;b.Width=Math.Max(b.Width,TextRenderer.MeasureText(text,b.Font).Width+24);return b;}
        Label Caption(string text) {return new Label{Text=text,AutoSize=true,ForeColor=Muted,MaximumSize=new Size(Math.Max(340,content.ClientSize.Width-28),0),Margin=new Padding(0,4,0,8)};}
        FlowLayoutPanel Line() {return new FlowLayoutPanel{FlowDirection=FlowDirection.LeftToRight,WrapContents=true,AutoSize=true,AutoSizeMode=AutoSizeMode.GrowAndShrink,Margin=new Padding(0,3,0,4),Width=Math.Max(360,content.ClientSize.Width-25)};}
        void AddAction(FlowLayoutPanel line,string text,string action,Color color,string confirm=null,bool restart=false) {
            line.Controls.Add(ActionButton(text,action,confirm,restart));
        }
        Button ActionButton(string text,string action,string confirm=null,bool restart=false) {
            var b=ButtonFor(text,restart?BootAccent:ButtonSurface,Ink);commands.Add(b);b.Enabled=!busy;
            b.Click+=async (a,e)=>{if(busy||(restart&&!CanReboot))return;if(confirm!=null && MessageBox.Show(L(confirm),Program.Name,MessageBoxButtons.YesNo,MessageBoxIcon.Warning,MessageBoxDefaultButton.Button2)!=DialogResult.Yes)return;bool ok=await RunAction(action);if(ok && restart){try{Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"shutdown.exe"),"/r /t 0"){UseShellExecute=false,CreateNoWindow=true});}catch(Exception ex){Record("ERROR","Boot request saved; restart manually.","Đã đặt yêu cầu boot; hãy khởi động lại thủ công.",Red,ex.ToString());}}};return b;
        }
        FlowLayoutPanel PageFlow() {var f=new FlowLayoutPanel{Dock=DockStyle.Top,AutoSize=true,AutoSizeMode=AutoSizeMode.GrowAndShrink,FlowDirection=FlowDirection.TopDown,WrapContents=false,Padding=new Padding(0,0,12,4)};content.Controls.Add(f);return f;}
        Control Card(string title,Label value){var card=new Panel{Dock=DockStyle.Fill,Height=62,BackColor=CardSurface,Padding=new Padding(12,7,10,5),Margin=new Padding(0,0,8,7)};RoundRegion(card,8);card.Paint+=(a,e)=>{e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;using(var path=Rounded(new Rectangle(0,0,card.Width-1,card.Height-1),8))using(var pen=new Pen(LineColor))e.Graphics.DrawPath(pen,path);};var cp=new TableLayoutPanel{Dock=DockStyle.Fill,ColumnCount=1,RowCount=2,Margin=new Padding(0),Padding=new Padding(0)};cp.RowStyles.Add(new RowStyle(SizeType.Percent,46));cp.RowStyles.Add(new RowStyle(SizeType.Percent,54));cp.Controls.Add(new Label{Text=title,AutoSize=true,ForeColor=Muted,Font=new Font("Segoe UI",9F),Margin=new Padding(0),Anchor=AnchorStyles.Left},0,0);value.AutoSize=true;value.MaximumSize=new Size(0,0);value.Font=new Font("Segoe UI Semibold",12F);value.Margin=new Padding(0);value.Anchor=AnchorStyles.Left;cp.Controls.Add(value,0,1);card.Controls.Add(cp);return card;}
        void SizeOverviewLog(){
            if(rootLayout==null||rootLayout.RowStyles.Count<3)return;
            float available=rootLayout.ClientSize.Height-rootLayout.Padding.Vertical-rootLayout.RowStyles[0].Height;
            float scale=rootLayout.RowStyles[0].Height/112f;
            float bodyPercent=currentPage=="Help"?100f:currentPage=="Overview"&&available>0?Math.Min(79f,Math.Max(62f,405f*scale/available*100f)):72f;
            if(logArea!=null)logArea.Visible=currentPage!="Help";
            if(Math.Abs(rootLayout.RowStyles[1].Height-bodyPercent)>0.5f){
                rootLayout.SuspendLayout();rootLayout.RowStyles[1].Height=bodyPercent;rootLayout.RowStyles[2].Height=100f-bodyPercent;rootLayout.ResumeLayout();
            }
        }
        void BuildOverview(){
            var page=new TableLayoutPanel{Dock=DockStyle.Top,ColumnCount=1,RowCount=5,AutoSize=true,AutoSizeMode=AutoSizeMode.GrowAndShrink,Padding=new Padding(0),Margin=new Padding(0)};for(int i=0;i<5;i++)page.RowStyles.Add(new RowStyle(SizeType.AutoSize));content.Controls.Add(page);
            installCard=new Panel{Dock=DockStyle.Top,Height=104,Margin=new Padding(0,0,0,6),Padding=new Padding(14,8,14,8)};
            var center=new TableLayoutPanel{Dock=DockStyle.Fill,ColumnCount=1,RowCount=3,Margin=new Padding(0)};
            center.RowStyles.Add(new RowStyle(SizeType.Absolute,20));center.RowStyles.Add(new RowStyle(SizeType.Percent,100));center.RowStyles.Add(new RowStyle(SizeType.Absolute,26));
            center.Controls.Add(installEyebrow,0,0);center.Controls.Add(overviewStatus,0,1);center.Controls.Add(installHint,0,2);installCard.Controls.Add(center);RoundRegion(installCard,11);page.Controls.Add(installCard,0,0);
            var cards=new TableLayoutPanel{Dock=DockStyle.Top,ColumnCount=3,RowCount=1,Height=59,Margin=new Padding(0,0,0,5)};for(int i=0;i<3;i++)cards.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,33.333f));
            cards.Controls.Add(Card("Boot mode",firmwareCard),0,0);cards.Controls.Add(Card("Secure Boot",secureCard),1,0);cards.Controls.Add(Card("EFI free space",spaceCard),2,0);page.Controls.Add(cards,0,1);
            var bootRow=new Panel{Dock=DockStyle.Top,Height=41,Margin=new Padding(0,0,0,5)};
            rebootButton=ActionButton("Boot to Local ISO Boot Menu","BootNext","Restart this computer now? Save all open work. A one-time UEFI BootNext request will be created; the permanent boot order is not changed.",true);
            rebootButton.Dock=DockStyle.Fill;rebootPlaceholder=ButtonFor("Install LocalISO Boot first",ButtonSurface,Ink);rebootPlaceholder.Dock=DockStyle.Fill;rebootPlaceholder.Enabled=false;
            bootRow.Controls.Add(rebootPlaceholder);bootRow.Controls.Add(rebootButton);page.Controls.Add(bootRow,0,2);
            var storage=new TableLayoutPanel{Dock=DockStyle.Top,ColumnCount=1,RowCount=2,AutoSize=true,Margin=new Padding(0,0,0,2)};
            var label=Caption("Boot engine storage — fixed, decrypted NTFS GPT volume");label.Margin=new Padding(0,0,0,2);storage.Controls.Add(label,0,0);
            var row=Line();row.Margin=new Padding(0);drive.Margin=new Padding(0,4,8,0);row.Controls.Add(drive);
            var refresh=ButtonFor("Refresh",ButtonSurface,Ink);refresh.Width=94;refresh.Height=33;refresh.Click+=(a,e)=>RefreshDrives();row.Controls.Add(refresh);storage.Controls.Add(row,0,1);page.Controls.Add(storage,0,3);
            var actions=new TableLayoutPanel{Dock=DockStyle.Top,ColumnCount=3,RowCount=1,Height=42,Margin=new Padding(0,1,0,0)};for(int i=0;i<3;i++)actions.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,33.333f));
            var check=ActionButton("Check EFI","Check");
            var install=ActionButton("Install","Install","Install LocalISO Boot on the selected drive? Back up recovery media and BitLocker recovery keys first. No repartitioning.");
            var uninstall=ActionButton("Uninstall","Uninstall","Remove LocalISO Boot's EFI entry and engine files? Other boot entries and ISO files are preserved.");
            foreach(var b in new[]{check,install,uninstall})b.Dock=DockStyle.Fill;
            actions.Controls.Add(check,0,0);actions.Controls.Add(install,1,0);actions.Controls.Add(uninstall,2,0);page.Controls.Add(actions,0,4);
            UpdateInstallState();
        }
        void RefreshDrives(){string before=drive.SelectedItem as string;drive.Items.Clear();foreach(var d in DriveInfo.GetDrives()){try{if(d.DriveType==DriveType.Fixed && d.IsReady && d.DriveFormat=="NTFS")drive.Items.Add(d.Name.Substring(0,2));}catch{}}if(renderOnly && drive.Items.Count==0)drive.Items.Add("C:");string preferred=before??Environment.GetEnvironmentVariable("SystemDrive");if(preferred!=null&&drive.Items.Contains(preferred))drive.SelectedItem=preferred;else if(drive.Items.Count>0)drive.SelectedIndex=0;}
        void ShowPage(string page) {
            currentPage=page;SizeOverviewLog();pageTitle.Text=L(page=="Overview"?"System overview":page);foreach(var b in navButtons){bool on=(string)b.Tag==page;b.BackColor=on?Color.FromArgb(60,64,70):Surface;b.ForeColor=Ink;((DarkButton)b).Selected=on;b.Invalidate();}
            // Persistent input controls are detached before disposing old page controls.
            if(drive.Parent!=null)drive.Parent.Controls.Remove(drive);if(bootName.Parent!=null)bootName.Parent.Controls.Remove(bootName);if(overviewStatus.Parent!=null)overviewStatus.Parent.Controls.Remove(overviewStatus);if(installHint.Parent!=null)installHint.Parent.Controls.Remove(installHint);if(installEyebrow.Parent!=null)installEyebrow.Parent.Controls.Remove(installEyebrow);foreach(var card in new[]{firmwareCard,secureCard,spaceCard})if(card.Parent!=null)card.Parent.Controls.Remove(card);
            foreach(Control c in content.Controls.Cast<Control>().ToArray())c.Dispose();installCard=null;rebootButton=null;rebootPlaceholder=null;commands.Clear();content.AutoScrollPosition=new Point(0,0);
            if(page=="Overview"){BuildOverview();RefreshLanguage();return;}
            var f=PageFlow();
            if(page=="Firmware") {

                f.Controls.Add(Caption("Manage LocalISO Boot's EFI files and entry. Other boot entries are preserved."));
                var row=Line();AddAction(row,"Status","Status",Blue);AddAction(row,"Repair EFI","Repair",Positive,"Repair the verified installation and recover an interrupted operation?");f.Controls.Add(row);
                f.Controls.Add(Caption("Move boot engine to another eligible drive. The old image is removed only after verified commit."));var move=Line();move.Controls.Add(drive);AddAction(move,"Move engine","Move",Blue,"Move the boot engine to the selected drive? Do not interrupt the operation.");f.Controls.Add(move);
                var bak=Line();AddAction(bak,"Backup EFI","Backup",Blue);AddAction(bak,"Restore backup","Restore",Positive,"Restore the matching v2 recovery backup? The app will never overwrite a foreign boot entry.");f.Controls.Add(bak);
            } else if(page=="Help") {
                BuildHelp(f);
            } else {
                f.Controls.Add(Caption("Custom Boot Menu name (v2.0 is appended automatically)."));var row=Line();row.Controls.Add(bootName);AddAction(row,"Apply boot name","Rename",Blue,"Rename only the verified v2 firmware entry?");f.Controls.Add(row);
                var history=Line();AddAction(history,"Setting History","History",Blue);f.Controls.Add(history);
                f.Controls.Add(Caption("Boot history records one-time boot requests from Windows, not proof that a particular ISO reached its desktop. Export the log to share a fault report."));
                var r=Line();var upd=ButtonFor("Check for updates",ButtonSurface,Ink);upd.Width=174;upd.Click+=async(a,e)=>await CheckUpdates(upd);r.Controls.Add(upd);f.Controls.Add(r);
            }
            RefreshLanguage();
        }
        void BuildHelp(FlowLayoutPanel f){
            var tabs=Line();
            foreach(string topic in new[]{"About","How to boot"}){var b=ButtonFor(topic,topic==helpTopic?Color.FromArgb(45,91,123):ButtonSurface,Ink);b.Width=144;b.Click+=(a,e)=>{helpTopic=topic;ShowPage("Help");};tabs.Controls.Add(b);}
            f.Controls.Add(tabs);
            if(helpTopic=="About"){
                f.Controls.Add(new Label{Text="LocalISO Boot v"+Program.Version,Font=new Font("Segoe UI Semibold",20F),ForeColor=Ink,AutoSize=true,Margin=new Padding(0,12,0,4)});
                f.Controls.Add(Caption("Boot ISO images from your internal drive without a USB stick."));
                f.Controls.Add(Caption("Project direction, development and testing: BaoNMT. Technical implementation: Codex 6.2 Sol."));
                f.Controls.Add(Caption("Ventoy 1.1.19 • GRUB2 File Manager 7.4.0 • GPL-3.0-or-later"));
                var actions=Line();var repo=ButtonFor("Project on GitHub",ButtonSurface,Ink);repo.Width=170;repo.Click+=(a,e)=>Process.Start(new ProcessStartInfo("https://github.com/Bao-1340/Local-ISO-Boot"){UseShellExecute=true});actions.Controls.Add(repo);
                var lic=ButtonFor("View licenses",ButtonSurface,Ink);lic.Click+=(a,e)=>ShowLicenses();actions.Controls.Add(lic);f.Controls.Add(actions);
            }else{
                f.Controls.Add(Caption("Restart and press the boot-menu key when the manufacturer's logo appears. Select LocalISO Boot v2.0 (or your custom name), then choose your ISO."));
                var table=new TableLayoutPanel{ColumnCount=2,RowCount=8,Width=Math.Max(340,content.ClientSize.Width-32),AutoSize=true,AutoSizeMode=AutoSizeMode.GrowAndShrink,MinimumSize=new Size(Math.Max(340,content.ClientSize.Width-32),0),BackColor=CardSurface,Padding=new Padding(10,4,10,4),Margin=new Padding(0,0,0,6)};
                table.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,55));table.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,45));
                string[,] rows={{"Manufacturer","Boot menu key"},{"Dell","F12"},{"HP","Esc → F9"},{"Lenovo","F12 / Fn+F12 / Novo"},{"ASUS","Esc / UEFI F8"},{"Acer","F12"},{"MSI","F11"},{"Toshiba / Dynabook","F12"}};
                for(int i=0;i<8;i++)for(int j=0;j<2;j++){var l=new Label{Text=rows[i,j],AutoSize=true,MaximumSize=new Size(Math.Max(135,(table.Width-25)/2),0),ForeColor=i==0?Muted:Ink,Font=new Font("Segoe UI",10F,i==0?FontStyle.Bold:FontStyle.Regular),Margin=new Padding(3,4,3,4)}; table.Controls.Add(l,j,i);}
                f.Controls.Add(table);
                f.Controls.Add(Caption("Keys vary by model. Acer may require F12 Boot Menu to be enabled; Lenovo may use the Novo button. Use the one-time menu, not a permanent boot-order change."));
                f.Controls.Add(Caption("Do not format the partition containing the ISO you are currently using. Keep independent recovery media available."));
            }
        }
        async Task CheckUpdates(Button button) {button.Enabled=false;try{string tag=await Task.Run(()=>{ServicePointManager.SecurityProtocol=SecurityProtocolType.Tls12;var req=(HttpWebRequest)WebRequest.Create("https://api.github.com/repos/Bao-1340/Local-ISO-Boot/releases/latest");req.UserAgent="LocalISOBoot/"+Program.Version;req.Timeout=8000;req.ReadWriteTimeout=8000;using(var resp=req.GetResponse())using(var s=new StreamReader(resp.GetResponseStream())){string json=s.ReadToEnd();var m=Regex.Match(json,"\\\"tag_name\\\"\\s*:\\s*\\\"([^\\\"]+)\\\"");if(!m.Success)throw new InvalidDataException("Version not returned.");return m.Groups[1].Value;}});var match=Regex.Match(tag,@"^v?(\d+\.\d+(?:\.\d+)?)");Version v;string msg=match.Success&&Version.TryParse(match.Groups[1].Value,out v)&&v>new Version(Program.Version)?"New release available: ":"Latest published release: ";string viMsg=msg.StartsWith("New")?"Có bản mới: ":"Bản phát hành mới nhất: ";Record("INFO",msg+tag,viMsg+tag,Neutral);if(MessageBox.Show(Bi(msg,viMsg)+tag+"\n"+L("Open GitHub releases?"),Program.Name,MessageBoxButtons.YesNo,MessageBoxIcon.Information)==DialogResult.Yes)Process.Start(new ProcessStartInfo("https://github.com/Bao-1340/Local-ISO-Boot/releases"){UseShellExecute=true});}catch(Exception ex){Record("WARN","Could not check for updates.","Không kiểm tra được bản cập nhật.",Amber,ex.ToString());}finally{if(!button.IsDisposed)button.Enabled=true;}}
        void ShowLicenses(){using(var f=new Form{Text="LocalISO Boot - "+L("Licenses"),Icon=Icon,StartPosition=FormStartPosition.CenterParent,Size=new Size(760,590),BackColor=Surface,ForeColor=Ink}){var t=new TextBox{Dock=DockStyle.Fill,Multiline=true,ReadOnly=true,WordWrap=true,ScrollBars=ScrollBars.Vertical,BackColor=CardSurface,ForeColor=Ink,BorderStyle=BorderStyle.FixedSingle};var content=new StringBuilder();var names=new List<string>(new[]{"license.Copyright","license.ThirdParty","license.GPL"});names.AddRange(Assembly.GetExecutingAssembly().GetManifestResourceNames().Where(n=>n.StartsWith("license.upstream.",StringComparison.Ordinal)).OrderBy(n=>n));foreach(string n in names){content.AppendLine("===== "+n+" =====");using(var stream=Assembly.GetExecutingAssembly().GetManifestResourceStream(n))using(var reader=new StreamReader(stream))content.AppendLine(reader.ReadToEnd()).AppendLine();}t.Text=content.ToString().Replace("\r\n","\n").Replace("\n",Environment.NewLine);f.Controls.Add(t);f.ShowDialog(this);}}
        sealed class EngineResult { public int ExitCode; public string Marker; public bool BootNextVerified; }
        EngineResult RunEngine(string path,string command,string selected,string name){
            var result=new EngineResult();
            using(var p=new Process()){p.StartInfo=Program.EngineStart(path,command,selected,name);
                p.OutputDataReceived+=(a,b)=>{if(b.Data!=null){if(b.Data.StartsWith("STATUS=",StringComparison.Ordinal))result.Marker=b.Data.Substring(7).Split(';')[0];if(b.Data.StartsWith("BootNext verified.",StringComparison.Ordinal))result.BootNextVerified=true;}Output(b.Data,false);};
                p.ErrorDataReceived+=(a,b)=>Output(b.Data,true);p.Start();p.BeginOutputReadLine();p.BeginErrorReadLine();p.WaitForExit();result.ExitCode=p.ExitCode;return result;}
        }
        internal static int LayoutTest(string destination){
            Directory.CreateDirectory(destination);
            try{
                if(ClassifyStatus(0,"HEALTHY")!=InstallState.Healthy||ClassifyStatus(0,"ABSENT")!=InstallState.Absent||ClassifyStatus(0,"READY")!=InstallState.Absent||ClassifyStatus(1,"HEALTHY")!=InstallState.Attention||ClassifyStatus(0,null)!=InstallState.Attention)throw new InvalidOperationException("Status classification failed.");
                foreach(var size in new[]{new Size(1100,770),new Size(850,610)})using(var f=new MainForm(true)){
                    f.StartPosition=FormStartPosition.Manual;f.Location=new Point(-10000,-10000);f.ShowInTaskbar=false;f.ClientSize=size;f.Show();Application.DoEvents();
                    if(f.vietnamese||f.drive.DrawMode!=DrawMode.Normal||f.drive.Items.Count==0||f.drive.SelectedItem==null)throw new InvalidOperationException("Default language or native drive selector invalid.");
                    if(f.navButtons.Count!=4||f.navButtons.Any(b=>(string)b.Tag=="ISO Library"||(string)b.Tag=="Diagnostics"))throw new InvalidOperationException("Navigation invalid.");
                    f.HandleOutput("SecureBoot: False",false);f.HandleOutput("EFI free bytes: 56613888",false);
                    foreach(bool vi in new[]{false,true}){
                        f.vietnamese=vi;f.ShowPage("Overview");
                        foreach(InstallState state in new[]{InstallState.Checking,InstallState.Absent,InstallState.Healthy,InstallState.Attention}){
                            f.SetInstallState(state);f.PerformLayout();Application.DoEvents();
                            if(f.rebootButton.Visible!=(state==InstallState.Healthy)||f.rebootButton.Enabled!=(state==InstallState.Healthy)||f.rebootPlaceholder.Visible==(state==InstallState.Healthy)||f.rebootPlaceholder.Enabled)throw new InvalidOperationException("Reboot gate failed: "+state);
                            if(state==InstallState.Healthy){f.busy=true;f.UpdateInstallState();if(f.rebootButton.Visible||f.rebootButton.Enabled)throw new InvalidOperationException("Busy reboot gate failed.");f.busy=false;f.UpdateInstallState();}
                            if(f.overviewStatus.Text!=f.L(state==InstallState.Healthy?"INSTALLED":state==InstallState.Absent?"NOT INSTALLED":state==InstallState.Checking?"CHECKING INSTALLATION":"NEEDS ATTENTION"))throw new InvalidOperationException("State translation failed.");
                            var actions=f.commands.OfType<Button>().Where(b=>b!=f.rebootButton).ToArray();
                            if(actions.Length!=3||actions[1].Parent!=actions[2].Parent||actions[1].Top!=actions[2].Top)throw new InvalidOperationException("Install/uninstall layout invalid.");
                            if(f.content.PointToClient(actions[1].PointToScreen(new Point(0,actions[1].Height))).Y>f.content.ClientSize.Height)throw new InvalidOperationException("Overview buttons not fully visible.");
                            if(f.log.Height<60)throw new InvalidOperationException("Activity log too small: "+f.log.Height+" content: "+f.content.ClientSize.Height+" form: "+f.ClientSize.Height);
                            SavePreview(f,destination,vi,size.Width,"Overview-"+state);
                        }
                        f.SetInstallState(InstallState.Healthy);
                        foreach(string page in new[]{"Firmware","Settings","Help"}){
                            f.helpTopic="About";f.ShowPage(page);f.PerformLayout();Application.DoEvents();SavePreview(f,destination,vi,size.Width,page);
                            if(page=="Help"){f.helpTopic="How to boot";f.ShowPage(page);f.PerformLayout();Application.DoEvents();SavePreview(f,destination,vi,size.Width,"Help-How-to-boot");}
                        }
                        if(f.status.Height<f.status.PreferredHeight)throw new InvalidOperationException("Header clipped.");
                    }
                }
                File.WriteAllText(Path.Combine(destination,"layout-test.txt"),"PASS: v3 UI 4 pages, 4 install states, reboot gate, EN/VI and two window sizes.");return 0;
            }catch(Exception e){File.WriteAllText(Path.Combine(destination,"layout-test.txt"),e.ToString());return 1;}
        }
        static void SavePreview(MainForm f,string destination,bool vi,int width,string page){
            using(var bitmap=new Bitmap(f.Width,f.Height)){f.DrawToBitmap(bitmap,new Rectangle(0,0,f.Width,f.Height));
                if(f.logArea.Visible)using(var graphics=Graphics.FromImage(bitmap)){
                    var pos=f.PointToClient(f.log.PointToScreen(Point.Empty));int y=pos.Y+SystemInformation.CaptionHeight+SystemInformation.FrameBorderSize.Height,x=pos.X+SystemInformation.FrameBorderSize.Width;var area=new Rectangle(x,y,f.log.Width,f.log.Height);graphics.SetClip(area);
                    using(var brush=new SolidBrush(f.log.BackColor))graphics.FillRectangle(brush,area);
                    var lines=new List<Tuple<string,Color,int>>();foreach(var entry in f.activities){string level=entry.Level=="OK"||entry.Level=="SUCCESS"?f.Bi("Success","Thành công"):entry.Level=="ERROR"?f.Bi("Error","Lỗi"):entry.Level=="WARN"?f.Bi("Warning","Cảnh báo"):f.Bi("Info","Thông tin");string line=entry.Time.ToString("HH:mm:ss")+"  "+level+"  •  "+f.Bi(entry.En,entry.Vi);var flags=TextFormatFlags.WordBreak|TextFormatFlags.NoPrefix|TextFormatFlags.Top|TextFormatFlags.Left;int height=TextRenderer.MeasureText(graphics,line,f.log.Font,new Size(area.Width,1000),flags).Height;lines.Add(Tuple.Create(line,entry.Color,height));}
                    int total=0,start=lines.Count;while(start>0&&total+lines[start-1].Item3<=area.Height){start--;total+=lines[start].Item3;}int lineY=area.Y;for(int i=start;i<lines.Count;i++){var item=lines[i];TextRenderer.DrawText(graphics,item.Item1,f.log.Font,new Rectangle(area.X,lineY,area.Width,item.Item3),item.Item2,TextFormatFlags.WordBreak|TextFormatFlags.NoPrefix|TextFormatFlags.Top|TextFormatFlags.Left);lineY+=item.Item3;}graphics.ResetClip();
                }bitmap.Save(Path.Combine(destination,"v3-"+(vi?"VI":"EN")+"-"+width+"-"+page.Replace(" ","-")+".png"),System.Drawing.Imaging.ImageFormat.Png);
            }
        }
    }
}
