// Règles YARA pour logiciels malveillants macOS connus.
// Source : airbnb/binaryalert (Apache-2.0), commit f979bcfc295a0ab4daa810ee224d4e96c3d45174,
// rules/public/malware/macos et rules/public/MachO.yara. Réunies en un fichier ; import et include
// retirés ; malware_macos_proton_rat_generic écartée (trop générique, risque de faux positifs).

private rule MachO
{
    meta:
        description = "Mach-O binaries"
    condition:
        uint32(0) == 0xfeedface or uint32(0) == 0xcefaedfe or uint32(0) == 0xfeedfacf or uint32(0) == 0xcffaedfe or uint32(0) == 0xcafebabe or uint32(0) == 0xbebafeca
}

rule malware_macos_apt_sofacy_xagent
{
    meta:
        description = "sofacy xagent for macOS"
        reference_1 = "http://researchcenter.paloaltonetworks.com/2017/02/unit42-xagentosx-sofacys-xagent-macos-tool/"
        reference_2 = "https://blog.malwarebytes.com/cybercrime/2017/03/two-new-mac-backdoors-discovered/"
        author = "@mimeframe"
        md5 = "4fe4b9560e99e33dabca553e2eeee510"
    strings:
        // malware commands
        $a1 = "remoteShell" ascii wide
        $a2 = "getInfoOSX" ascii wide
        $a3 = "ftpUpload" ascii wide
        $a4 = "startUploading" ascii wide
        $a5 = "deleteFile:"  ascii wide
        $a6 = "executeShellCommand" ascii wide
        $a7 = "getFirefoxPassword" ascii wide
        $a8 = "generateRandomPathAndName" ascii wide
        $a9 = "createCryptPacket" ascii wide
        $a10 = "CameraShot" ascii wide
        $a11 = "7Cryptor" ascii wide
        $a12 = "8ICryptor" ascii wide
        $a13 = "Keylogger" ascii wide
        $a14 = "BootXLoader" ascii wide
        $a15 = "InjectApp" ascii wide
        // unique malware strings
        $b1 = "/Project/XAgentOSX/" ascii wide
        $b2 = "XLoader_OSX" fullword ascii wide
        $b3 = "<span class='keylog_user_keys'>" ascii wide
        $b4 = "<span class='keylog_process'>" ascii wide
        $b5 = "<span class='keylog_spec_key'>" ascii wide
        $b6 = "<font size=4 color=red><pre>Stop take screenshot</pre></font>" ascii wide
        // c2 domains
        $c1 = "http://23.227.196.215/" ascii wide
        $c2 = "http://apple-iclods.org/" ascii wide
        $c3 = "http://apple-checker.org/" ascii wide
        $c4 = "http://apple-uptoday.org/" ascii wide
        $c5 = "http://apple-search.info" ascii wide
        // c2 URL paths
        $d1 = "watch/?" fullword ascii wide
        $d2 = "search/?" fullword ascii wide
        $d3 = "find/?" fullword ascii wide
        $d4 = "results/?" fullword ascii wide
        $d5 = "open/?" fullword ascii wide
        $d6 = "search/?" fullword ascii wide
        $d7 = "close/?" fullword ascii wide
        // c2 URL parameters
        $e1 = "itwm=" fullword ascii wide
        $e2 = "text=" fullword ascii wide
        $e3 = "from=" fullword ascii wide
        $e4 = "itwm=" fullword ascii wide
        $e5 = "ags=" fullword ascii wide
        $e6 = "btnG=" fullword ascii wide
        $e7 = "oprnd=" fullword ascii wide
        $e8 = "itwm=" fullword ascii wide
        $e9 = "utm=" fullword ascii wide
        $e10 = "channel=" fullword ascii wide
    condition:
        MachO and (5 of ($a*) or any of ($b*) or any of ($c*) or 4 of ($d*) or 5 of ($e*))
}

rule malware_macos_bella
{
    meta:
        description = "Bella is a pure python post-exploitation data mining tool & remote administration tool for macOS."
        reference = "https://github.com/Trietptm-on-Security/Bella"
        author = "@mimeframe"
    strings:
        // Bella.py
        $a1 = "Verified! [2FV Enabled] Account ->" wide ascii
        $a2 = "There is no root shell to perform this command. See [rooter] manual entry." wide ascii
        $a3 = "Attempt to escalate Bella to root through a variety of attack vectors." wide ascii
        $a4 = "BELLA IS NOW RUNNING. CONNECT TO BELLA FROM THE CONTROL CENTER." wide ascii
        // Control Center.py
        $b1 = "user_pass_phish" fullword wide ascii
        $b2 = "bella_info" fullword wide ascii
        $b3 = "get_root" fullword wide ascii
        // Builder
        $c1 = "Please specify a bella server." wide ascii
        $c2 = "What port should Bella connect on [Default is 4545]:" wide ascii
    condition:
        any of ($a*) or all of ($b*) or all of ($c*)
}

rule malware_macos_macspy
{
    meta:
        description = "macSpy is a malware-as-a-service (MaaS) product advertised as the most sophisticated Mac spyware ever"
        reference = "https://www.alienvault.com/blogs/labs-research/macspy-os-x-rat-as-a-service"
        author = "AlienVault Labs"
        md5 = "6c03e4a9bcb9afaedb7451a33c214ae4"
    strings:
        $header0 = {cf fa ed fe}
        $header1 = {ce fa ed fe}
        $header2 = {ca fe ba be}
        $c1 = { 76 31 09 00 76 32 09 00 76 33 09 00 69 31 09 00 69 32 09 00 69 33 09 00 69 34 09 00 66 31 09 00 66 32 09 00 66 33 09 00 66 34 09 00 74 63 3A 00 }
    condition:
        ($header0 at 0 or $header1 at 0 or $header2 at 0) and $c1
}

rule malware_macos_marten4n6_evilosx
{
    meta:
        description = "EvilOSX is a pure python, post-exploitation, RAT (Remote Administration Tool) for macOS / OSX."
        reference = "https://github.com/Marten4n6/EvilOSX"
        author = "@mimeframe"
    strings:
        // EvilOSX.py commands
        $a1 = "icloud_phish_stop" fullword wide ascii
        $a2 = "icloud_contacts" fullword wide ascii
        $a3 = "itunes_backups" fullword wide ascii
        $a4 = "chrome_passwords" fullword wide ascii
        $a5 = "Starting EvilOSX..." wide ascii
    condition:
        4 of ($a*)
}

rule malware_macos_neoneggplant_eggshell
{
    meta:
        description = "EggShell is an iOS and macOS post exploitation surveillance pentest tool written in Python."
        reference = "https://github.com/neoneggplant/EggShell"
        author = "@mimeframe"
    strings:
        // eggshell.py
        $a1 = "Created By Lucas Jackson (@neoneggplant)" wide ascii
        $a2 = "SET LHOST (Leave blank for" wide ascii
        $a3 = "SET LPORT (Leave blank for" wide ascii
        // esplios
        $b1 = "/tmp/.esplog" wide ascii
        $b2 = "spGHbigdxMBJpbOCAr3rnS3inCdYQyZV" wide ascii
        $b3 = "keylogclear" wide ascii
        $b4 = "getpasscode" wide ascii
        // esplosx
        $c1 = "spGHbigdxMBJpbOCAr3rnS3inCdYQyZV" wide ascii
        $c2 = "getfacebook" wide ascii
        $c3 = "type is eggsu" wide ascii
        $c4 = "rmpersistence" wide ascii
    condition:
        all of ($a*) or 3 of ($b*) or 3 of ($c*)
}

