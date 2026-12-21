local sys = require "luci.sys"
local util = require "luci.util"

local m = Map("stealth-suite", translate("Stealth Suite Core – Backup and Restore"),
        translate("Export or import only Stealth Suite core-owned configuration. DNS protection data has its own separate backup page. External PBR, mwan3/mwan4, SQM, firewall and resolver package configuration is never copied or rewritten."))

local s = m:section(SimpleSection)
local info = s:option(DummyValue, "_core_backup_scope", translate("Core backup scope"))
info.rawhtml = false
info.default = translate("Includes /etc/config/stealth-suite as a whole, including supported module policies, tunables definitions, routing/QoS ownership records and device labels stored in Stealth Suite UCI sections. It excludes DNS feeds/rules/cache, active runtime state, secrets in other packages, and all external package configuration files.")

local create = s:option(Button, "_create_core_backup", translate("Create core backup"))
create.inputtitle = translate("Create core backup")
create.inputstyle = "apply"
create.write = function(self, section)
        local log = "/tmp/stealth-suite-core-backup-create.log"
        local rc = sys.call("/usr/sbin/stealth-suite backup create >" .. util.shellquote(log) .. " 2>&1")
        if rc ~= 0 then
                self.description = translate("Core backup creation failed. See the action output below.")
        else
                self.description = translate("Core backup created. Download it below and store it off-router.")
        end
end

local download = s:option(FileUpload, "_download_core_backup", translate("Download an existing core backup"))
download.root_directory = "/tmp/stealth-suite-core-backups"
download.browser = true
download.enable_upload = false
download.enable_remove = false
download.enable_download = true
download.description = translate("Core archives are stored in temporary memory and are removed on reboot. Download and retain them securely off-router.")
download.write = function(self, section, value) end

local restore_path = nil
local upload = s:option(FileUpload, "_upload_core_backup", translate("Upload a core backup"))
upload.root_directory = "/tmp/stealth-suite-core-restore"
upload.browser = true
upload.enable_upload = true
upload.enable_remove = false
upload.enable_download = false
upload.description = translate("The archive is checked for path safety, member types, checksums, UCI syntax and device-label uniqueness before the live core configuration is replaced.")
upload.write = function(self, section, value)
        restore_path = value
end

local restore = s:option(Button, "_restore_core_backup", translate("Restore core configuration"))
restore.inputtitle = translate("Validate and restore core configuration")
restore.inputstyle = "reset"
restore.write = function(self, section)
        local root = "/tmp/stealth-suite-core-restore"
        local path = restore_path
        if type(path) ~= "string" or path == "" then
                self.description = translate("Upload a core backup archive first.")
                return
        end
        if path:sub(1, #root + 1) ~= root .. "/" then
                local name = path:match("([^/]+)$")
                if not name or name:match("[^A-Za-z0-9_.-]") then
                        self.description = translate("The selected archive path is invalid.")
                        return
                end
                path = root .. "/" .. name
        end
        local name = path:match("([^/]+)$")
        if not name or not name:match("^stealth%-suite%-core%-.*%.tar%.gz$") or name:match("[^A-Za-z0-9_.-]") then
                self.description = translate("Choose a Stealth Suite core .tar.gz archive with a simple filename.")
                return
        end
        local log = "/tmp/stealth-suite-core-backup-restore.log"
        local rc = sys.call("/usr/sbin/stealth-suite backup restore " .. util.shellquote(path) .. " >" .. util.shellquote(log) .. " 2>&1")
        sys.call("rm -f " .. util.shellquote(path))
        restore_path = nil
        if rc ~= 0 then
                self.description = translate("Core restore was rejected or failed. The live configuration was kept unchanged; see the action output below.")
        else
                self.description = translate("Core configuration restored with activation switches disabled and safe mode enabled. No external package configuration was changed and no service was reloaded. Review the imported definitions and explicitly enable features when ready.")
        end
end

local output = m:section(SimpleSection)
output.template = "stealth-suite/core-backup-output"

return m
