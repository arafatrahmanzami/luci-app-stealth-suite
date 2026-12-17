local sys = require "luci.sys"
local util = require "luci.util"

local m = Map("stealth-adblock", translate("Stealth Suite – Backup and Restore"),
        translate("Create a private backup of Stealth Suite settings, feed caches and local rules, or restore a previously exported archive. Restore does not activate or switch the live DNS resolver."))

local s = m:section(NamedSection, "main", "core", translate("Backup and restore"))
s.addremove = false

local status = s:option(DummyValue, "_backup_info", translate("Backup contents"))
status.rawhtml = false
status.default = translate("The archive includes the Stealth Suite UCI configuration, feed registry and settings, normalized feed caches, permanent allow/block rules and temporary allow rules. It excludes active resolver fragments, unrelated router configuration, crontab contents, DNS query history and statistics snapshots.")

local create = s:option(Button, "_create_backup", translate("Create a backup"))
create.inputtitle = translate("Create backup")
create.inputstyle = "apply"
create.write = function(self, section)
        local log = "/tmp/stealth-adblock-backup-create.log"
        local rc = sys.call("/usr/sbin/stealth-adblock backup create >" .. util.shellquote(log) .. " 2>&1")
        if rc ~= 0 then
                self.description = translate("Backup creation failed. See the action output below.")
        else
                self.description = translate("Backup created. Select it in the download field below to save it to your computer.")
        end
end

local download = s:option(FileUpload, "_download_backup", translate("Download an existing backup"))
download.root_directory = "/tmp/stealth-adblock-backups"
download.browser = true
download.enable_upload = false
download.enable_remove = false
download.enable_download = true
download.description = translate("Choose a generated archive and use Download. Backup archives are stored in temporary memory and are removed on reboot; save them off-router.")
download.write = function(self, section, value) end

local restore_path = nil
local upload = s:option(FileUpload, "_restore_archive", translate("Upload a backup to restore"))
upload.root_directory = "/tmp/stealth-adblock-restore"
upload.browser = true
upload.enable_upload = true
upload.enable_remove = false
upload.enable_download = false
upload.description = translate("Upload a Stealth Suite .tar.gz backup. The archive is checked before any persistent configuration or rule file is changed.")
upload.write = function(self, section, value)
        restore_path = value
end

local restore = s:option(Button, "_restore_backup", translate("Restore uploaded backup"))
restore.inputtitle = translate("Validate and restore")
restore.inputstyle = "reset"
restore.write = function(self, section)
        local root = "/tmp/stealth-adblock-restore"
        local path = restore_path
        if type(path) ~= "string" or path == "" then
                self.description = translate("Upload or select a backup archive first.")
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
        if not name or not name:match("%.tar%.gz$") or name:match("[^A-Za-z0-9_.-]") then
                self.description = translate("Choose a .tar.gz backup archive with a simple filename.")
                return
        end
        local log = "/tmp/stealth-adblock-backup-restore.log"
        local rc = sys.call("/usr/sbin/stealth-adblock backup restore " .. util.shellquote(path) .. " >" .. util.shellquote(log) .. " 2>&1")
        sys.call("rm -f " .. util.shellquote(path))
        restore_path = nil
        if rc ~= 0 then
                self.description = translate("Restore was rejected or failed. Existing settings were kept or rolled back; see the action output below.")
        else
                self.description = translate("Backup restored. Review the restored sources and local rules, then use Apply on the Status page to activate them.")
        end
end

local output = m:section(SimpleSection)
output.template = "stealth-suite/backup-output"

return m
