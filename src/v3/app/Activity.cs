using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace BaoNMT.BootLocalISO {
    sealed partial class MainForm {
        readonly HashSet<string> reported=new HashSet<string>();
        bool cleanupOnly, rootRetained;
        void WriteTechnical(string level,string message) {
            if(!fileLogging)return;
            lock(diskLogLock)try{File.AppendAllText(logFile,DateTime.Now.ToString("HH:mm:ss.fff")+" ["+level+"] "+message+Environment.NewLine,new UTF8Encoding(false));}catch{fileLogging=false;}
        }
        void Record(string level,string en,string vi,Color color,string technical=null){
            WriteTechnical(level,technical??en);
            if(IsDisposed)return;
            if(InvokeRequired){try{BeginInvoke((Action)(()=>AddActivity(level,en,vi,color)));}catch(InvalidOperationException){}}
            else AddActivity(level,en,vi,color);
        }
        void AddActivity(string level,string en,string vi,Color color) {
            if(IsDisposed)return;var a=new Activity{Time=DateTime.Now,Level=level,En=en,Vi=vi,Color=color};activities.Add(a);
            if(activities.Count>1000){activities.RemoveAt(0);log.Clear();foreach(var item in activities)DisplayActivity(item);}
            else DisplayActivity(a);UpdateLogLocation();
        }
        void DisplayActivity(Activity a){
            string label=a.Level=="OK"||a.Level=="SUCCESS"?Bi("Success","Thành công"):a.Level=="ERROR"?Bi("Error","Lỗi"):a.Level=="WARN"?Bi("Warning","Cảnh báo"):Bi("Info","Thông tin");
            log.SelectionStart=log.TextLength;log.SelectionLength=0;log.SelectionColor=a.Color;
            log.AppendText(a.Time.ToString("HH:mm:ss")+"  "+label+"  ·  "+Bi(a.En,a.Vi)+Environment.NewLine);
            log.SelectionColor=Neutral;log.ScrollToCaret();
        }
        void ExportLog(){
            using(var d=new SaveFileDialog{Filter=Bi("Text log (*.txt)|*.txt","Nhật ký (*.txt)|*.txt"),FileName="LocalISOBoot-diagnostics.txt",Title=Bi("Export technical details","Xuất log kỹ thuật")})
                if(d.ShowDialog(this)==DialogResult.OK)try{
                    if(!String.IsNullOrEmpty(logFile)&&File.Exists(logFile)){lock(diskLogLock)File.Copy(logFile,d.FileName,true);}
                    else File.WriteAllText(d.FileName,log.Text,new UTF8Encoding(true));
                    Record("OK","Log exported: "+d.FileName,"Đã xuất nhật ký: "+d.FileName,Green);
                }catch(Exception ex){Record("ERROR","Could not export log.","Không xuất được nhật ký.",Red,ex.ToString());}
        }
        void Once(string key,string level,string en,string vi,Color color){if(reported.Add(key))AddActivity(level,en,vi,color);}
        void Output(string line,bool stderr) {
            if(String.IsNullOrWhiteSpace(line))return;
            WriteTechnical(stderr?"STDERR":"ENGINE",line);
            if(IsDisposed)return;
            try{BeginInvoke((Action)(()=>HandleOutput(line,stderr)));}catch(InvalidOperationException){}
        }
        void HandleOutput(string line,bool stderr){
            if(IsDisposed)return;
            var m=Regex.Match(line,@"SecureBoot\s*:\s*(True|False)",RegexOptions.IgnoreCase);
            if(m.Success){bool enabled=String.Equals(m.Groups[1].Value,"True",StringComparison.OrdinalIgnoreCase);secureState=enabled?"Enabled":"Disabled";secureCard.Text=L(secureState);secureCard.ForeColor=enabled?Amber:Green;firmwareCard.Text="UEFI x64";Once("secure","INFO",enabled?"Secure Boot is enabled.":"Secure Boot is disabled.",enabled?"Secure Boot đang bật.":"Secure Boot đã tắt.",enabled?Amber:Green);}
            var free=Regex.Match(line,@"free (\d+) bytes",RegexOptions.IgnoreCase);if(!free.Success)free=Regex.Match(line,@"EFI free bytes:\s*(\d+)",RegexOptions.IgnoreCase);
            long n;if(free.Success&&long.TryParse(free.Groups[1].Value,out n)){string amount=(n/1048576d).ToString("F1")+" MiB";spaceCard.Text=amount;Once("esp-"+amount,"OK","EFI partition verified. Free space: "+amount,"Đã xác minh phân vùng EFI. Còn trống: "+amount,Green);}
            if(line.StartsWith("STATUS=")){
                string v=line.Substring(7).Split(';')[0];
                if(v=="READY")Once("ready","OK","System ready for installation. No changes made.","Hệ thống đủ điều kiện cài đặt. Chưa có thay đổi.",Green);
                if(v=="HEALTHY")Once("healthy","OK","Boot entry and engine verified.","Mục khởi động và bộ khởi động đã được xác minh.",Green);
            }
            if(line.StartsWith("Engine: ")){enginePath=line.Substring(8).Split(new[]{" | "},StringSplitOptions.None)[0];Once("engine-"+enginePath,"INFO","Engine location: "+enginePath,"Vị trí bộ khởi động: "+enginePath,Neutral);}
            if(line.StartsWith("Legacy v1/v5 state detected"))Once("legacy","INFO","Previous installation retained for recovery.","Giữ bản cài cũ để dự phòng.",Neutral);
            if(line.StartsWith("Backup verified: ")){string path=line.Substring(17).Split(new[]{" (engine"},StringSplitOptions.None)[0];Once("backup","OK","Backup saved: "+path,"Đã lưu bản sao lưu: "+path,Green);}
            if(line.StartsWith("Engine access restored: "))Once("access-restored","OK","Verified engine folder access restored. Explorer can browse read-only.","Đã khôi phục quyền thư mục bộ khởi động. Explorer có thể truy cập chỉ đọc.",Green);
            if(line.StartsWith("Engine root permissions repaired: "))Once("acl-repaired","OK","Storage folder permissions repaired.","Đã sửa quyền truy cập thư mục lưu bộ khởi động.",Green);
            if(line.StartsWith("Engine root permissions will be repaired"))Once("acl-needed","INFO","The empty storage folder will be secured during installation.","Thư mục lưu trữ trống sẽ được thiết lập quyền bảo vệ khi cài đặt.",Neutral);
            if(line.StartsWith("INSTALL_ROLLBACK_OK:"))Once("install-rollback","OK","Failed installation rolled back. You can retry Install.","Đã hoàn tác bản cài lỗi. Có thể thử Cài đặt lại.",Green);
            if(line.StartsWith("CLEANUP_ONLY:")){cleanupOnly=true;Once("cleanup-only","INFO","No active installation state. Only checking the selected drive for an empty folder; firmware entries are unchanged.","Không có trạng thái cài đặt. Chỉ kiểm tra thư mục trống trên ổ đã chọn; không thay đổi mục khởi động.",Neutral);}
            if(line.StartsWith("Engine root removed: ")){string path=line.Substring("Engine root removed: ".Length);Once("root-removed-"+path,"OK","Removed empty folder: "+path,"Đã xóa thư mục trống: "+path,Green);}
            if(line.StartsWith("Engine root absent: ")){string path=line.Substring("Engine root absent: ".Length);Once("root-absent-"+path,"INFO","Folder is already absent: "+path,"Thư mục không còn: "+path,Neutral);}
            if(line.StartsWith("Uninstalled."))Once("removed","OK","LocalISO Boot removed; other boot entries are unchanged.","Đã gỡ LocalISO Boot; các mục khởi động khác giữ nguyên.",Green);
            if(line.StartsWith("BootNext verified."))Once("next","OK","Next restart will enter LocalISO Boot once.","Lần khởi động tới sẽ vào LocalISO Boot một lần.",Green);
            if(line.StartsWith("Engine already on selected drive"))Once("same","INFO","Engine is already on the selected drive.","Bộ khởi động đã nằm trên ổ đã chọn.",Neutral);
            if(line.StartsWith("Boot label unchanged"))Once("same","INFO","Boot menu name is unchanged.","Tên Boot Menu không thay đổi.",Neutral);
            if(line.StartsWith("Drive ")&&line.Contains("[eligible]")){var d=Regex.Match(line,@"^Drive ([A-Z]:).*free (\d+)",RegexOptions.IgnoreCase);if(d.Success&&long.TryParse(d.Groups[2].Value,out n)){string info=d.Groups[1].Value+" ("+(n/1073741824d).ToString("F1")+" GiB)";Once("drive-"+info,"OK","Eligible drive: "+info,"Ổ đủ điều kiện: "+info,Green);}}
            var h=Regex.Match(line,@"^([^	]+)	([A-Z_]+)(?: (Boot[0-9A-F]+))?");
            if(h.Success){DateTime time;if(DateTime.TryParse(h.Groups[1].Value,out time)){string suffix=" · "+time.ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss");string e=h.Groups[2].Value;string cmd=e.Replace("_VERIFIED","").Replace("_STATE","");string action=cmd=="BOOT_REQUEST"?"BootNext":cmd.Length>0?cmd.Substring(0,1)+cmd.Substring(1).ToLowerInvariant():cmd;AddActivity("INFO",action+suffix+(h.Groups[3].Success?" · "+h.Groups[3].Value:""),Language.Translate(action,true)+suffix+(h.Groups[3].Success?" · "+h.Groups[3].Value:""),Neutral);}}
            if(line.StartsWith("ERROR:",StringComparison.OrdinalIgnoreCase)) {
                string err=line.Substring(6).Trim();string en=null,vi=null;
                if(err.IndexOf("Secure Boot is enabled",StringComparison.OrdinalIgnoreCase)>=0){en="Secure Boot is enabled. Disable it in firmware before using this tool.";vi="Secure Boot đang bật. Tắt trong UEFI trước khi sử dụng.";secureState="Enabled";secureCard.Text=L(secureState);secureCard.ForeColor=Amber;}
                else if(err.Contains("Insufficient ESP")||err.Contains("EFI free space")){en="Not enough free EFI space.";vi="Phân vùng EFI không đủ dung lượng trống.";}
                else if(err.Contains("Insufficient engine storage")||err.Contains("113 MiB")){en="Not enough free space on the selected drive (113 MiB required).";vi="Ổ đã chọn không đủ chỗ trống (cần 113 MiB).";}
                else if(err.Contains("fully decrypted")||err.Contains("encryption state")){en="The selected drive must be fully decrypted.";vi="Ổ đã chọn phải được giải mã hoàn toàn.";}
                else if(err.Contains("UEFI boot required")){en="UEFI is required; Legacy BIOS is not supported.";vi="Cần khởi động UEFI; không hỗ trợ Legacy BIOS.";}
                else if(err.Contains("GPT")||err.Contains("fixed, ready NTFS")||err.Contains("drive letter")){en="Select a valid internal NTFS drive on a GPT disk.";vi="Chọn ổ NTFS hợp lệ trên đĩa GPT nội bộ.";}
                else if(err.Contains("Incomplete installation detected")){en="An incomplete installation exists. Use Repair in Firmware, or Uninstall.";vi="Có bản cài dang dở. Dùng Sửa lỗi EFI trong Boot UEFI hoặc Gỡ cài đặt.";}
                else if(err.Contains("Untrusted engine root contains files")){en="The storage folder is not protected and contains data. Choose another drive or back up and move its contents; no files were changed.";vi="Thư mục lưu trữ chưa được bảo vệ và còn dữ liệu. Chọn ổ khác hoặc sao lưu và di chuyển dữ liệu; không có file nào bị thay đổi.";}
                else if(err.Contains("Untrusted directory")||err.Contains("Untrusted engine root")||err.Contains("Engine root changed")||err.Contains("Reparse point")){en="Storage directory permissions or path are unsafe. Export details; existing data is preserved.";vi="Quyền hoặc đường dẫn thư mục lưu trữ không an toàn. Xuất log chi tiết; dữ liệu hiện có được giữ nguyên.";}
                else if(err.Contains("already installed")){en="Already installed. Use Repair or Move.";vi="Đã cài đặt. Hãy dùng Sửa lỗi hoặc Chuyển ổ lưu trữ.";}
                else if(err.Contains("not installed")){en="LocalISO Boot v2 is not installed.";vi="LocalISO Boot v2 chưa được cài đặt.";}
                else if(err.Contains("Interrupted transaction")||err.Contains("Entry incomplete")){en="Installation needs recovery. Run Repair.";vi="Bản cài cần khôi phục. Hãy bấm Sửa lỗi EFI.";}
                else if(err.Contains("No recovery backup")){en="No recovery backup found.";vi="Không tìm thấy bản sao lưu.";}
                else if(err.Contains("Boot name must")){en="Use 1–40 ASCII letters, numbers, spaces, dots, underscores or hyphens for the boot name.";vi="Tên Boot Menu cần 1–40 ký tự không dấu: chữ, số, khoảng trắng, dấu chấm, gạch dưới hoặc gạch ngang.";}
                else if(err.Contains("Another BootNext")){en="Another one-time boot request is already pending.";vi="Đang có yêu cầu khởi động một lần khác.";}
                if(en!=null)Once("error-"+en,"ERROR",en,vi,Red);
            } else if(line.IndexOf("WARNING:",StringComparison.OrdinalIgnoreCase)>=0){
                if(line.Contains("INSTALL_ROLLBACK_INCOMPLETE:"))Once("rollback-incomplete","WARN","Rollback could not safely finish. Recovery state was retained; use Repair or Uninstall.","Không thể hoàn tác an toàn toàn bộ. Đã giữ trạng thái khôi phục; dùng Sửa lỗi EFI hoặc Gỡ cài đặt.",Amber);
                else if(line.Contains("Engine root retained:")){rootRetained=true;Once("root-retained","WARN","Engine folder retained; it contains data or could not be safely removed. Export details for the reason.","Giữ lại thư mục bộ khởi động vì còn dữ liệu hoặc không thể xóa an toàn. Xuất log để xem lý do.",Amber);}
                else if(line.Contains("not eligible:")){var d=Regex.Match(line,@"Drive ([A-Z]:)",RegexOptions.IgnoreCase);if(d.Success)Once("ineligible-"+d.Groups[1].Value,"WARN","Drive "+d.Groups[1].Value+" is not eligible.","Ổ "+d.Groups[1].Value+" không đủ điều kiện.",Amber);}
                else Once("warning","WARN","A warning was reported. Export details to review.","Có cảnh báo. Xuất log chi tiết để xem thêm.",Amber);
            }
        }
        async Task<bool> RunAction(string command){
            if(busy||(command=="BootNext"&&!CanReboot))return false;
            busy=true;reported.Clear();cleanupOnly=false;rootRetained=false;
            bool statusOperation=command!="History";
            if(statusOperation)SetInstallState(InstallState.Checking);else UpdateInstallState();
            foreach(var c in commands)c.Enabled=false;drive.Enabled=bootName.Enabled=false;
            operation=command;phase="running";UpdateStatus();status.ForeColor=Color.FromArgb(157,183,207);
            string work=null;string selected=drive.SelectedItem as string;string name=bootName.Text;
            Record("INFO","Starting: "+LFor(command,false),"Đang thực hiện: "+LFor(command,true),Neutral);
            try{
                work=await Task.Run(()=>Program.Extract(command));
                var result=await Task.Run(()=>RunEngine(work,command,selected,name));
                if(result.ExitCode==0 && new[]{"Install","Upgrade","Repair","Move","Rename","Restore","Uninstall"}.Contains(command)){
                    string verify=command=="Uninstall"?"Probe":"Status";
                    result=await Task.Run(()=>RunEngine(work,verify,selected,name));
                }
                if(result.ExitCode!=0)throw new InvalidOperationException("PowerShell exit code "+result.ExitCode+". Review log; recovery state remains available.");
                if(statusOperation){
                    var outcome=ClassifyStatus(result.ExitCode,result.Marker);
                    if(outcome==InstallState.Attention || (command=="BootNext"&&(!result.BootNextVerified||outcome!=InstallState.Healthy)))throw new InvalidOperationException("Installation could not be verified.");
                    if(command=="Uninstall"&&outcome!=InstallState.Absent)throw new InvalidOperationException("Uninstall verification did not confirm absence.");
                    if(new[]{"Install","Upgrade","Repair","Move","Rename","Restore","Backup"}.Contains(command)&&outcome!=InstallState.Healthy)throw new InvalidOperationException("Expected verified installed state.");
                    SetInstallState(outcome);
                }
                phase="success";UpdateStatus();status.ForeColor=rootRetained?Amber:Green;
                if(cleanupOnly)Record(rootRetained?"WARN":"OK",rootRetained?"Cleanup checked; folder retained.":"Empty-folder cleanup completed.",rootRetained?"Đã kiểm tra dọn dẹp; thư mục được giữ lại.":"Đã dọn thư mục trống.",rootRetained?Amber:Green);
                else Record(rootRetained?"WARN":"SUCCESS",LFor(command,false)+(rootRetained?" completed; engine folder retained.":" completed."),LFor(command,true)+(rootRetained?" hoàn tất; giữ lại thư mục bộ khởi động.":" thành công."),rootRetained?Amber:Green);
                return true;
            }catch(Exception e){
                phase="failed";UpdateStatus();status.ForeColor=Red;if(statusOperation)SetInstallState(InstallState.Attention);
                Record("ERROR",LFor(command,false)+" failed. Export details for troubleshooting.",LFor(command,true)+" thất bại. Xuất log chi tiết để kiểm tra lại.",Red,e.ToString());return false;
            }finally{
                if(work!=null)try{Program.Clean(work);}catch(Exception e){Record("WARN","Temporary files could not be removed.","Không dọn được file tạm.",Amber,e.ToString());}
                busy=false;foreach(var c in commands)c.Enabled=true;drive.Enabled=bootName.Enabled=true;UpdateInstallState();
            }
        }
        static string LFor(string key,bool vi){return Language.Translate(key,vi);}
    }
}
