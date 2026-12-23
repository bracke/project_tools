with Ada.Characters.Latin_1;
with Ada.Directories;
with Ada.Strings.Unbounded;

with AUnit.Assertions;

with Project_Tools.Files;
with Project_Tools.Packaging;
with Project_Tools.Processes;
with Project_Tools.Text;

package body Project_Tools_Test_Suite.Packaging_Tests is

   use AUnit.Assertions;
   use Ada.Strings.Unbounded;

   package Packaging renames Project_Tools.Packaging;

   LF : constant Character := Ada.Characters.Latin_1.LF;

   function "+" (Item : String) return Unbounded_String renames To_Unbounded_String;

   function Has (Text, Pattern : String) return Boolean renames Project_Tools.Text.Contains;

   function Sample return Packaging.Application is
     (Program      => +"demo",
      Display_Name => +"Demo",
      Identifier   => +"dk.example.demo",
      Summary      => +"A demonstration",
      Description  => +("First line." & LF & LF & "Second ""quoted"" paragraph."),
      Maintainer   => +"Somebody <somebody@example.org>",
      Homepage     => +"https://example.org/demo",
      License      => +"MIT",
      Deb_Section  => +"utils",
      Mac_Category => +"public.app-category.utilities",
      Mac_Icon     => Null_Unbounded_String);

   overriding function Name (Item : Version_Test) return AUnit.Message_String is
      pragma Unreferenced (Item);
   begin
      return AUnit.Format ("Packaging versions");
   end Name;

   overriding procedure Run_Test (Item : in out Version_Test) is
      pragma Unreferenced (Item);
   begin
      Assert (Packaging.Leading_Version ("0.1.0") = "0.1.0", "plain version");
      Assert (Packaging.Leading_Version ("0.1.0-dev-abc1234") = "0.1.0", "suffix dropped");
      Assert (Packaging.Leading_Version ("1.2.3.4") = "1.2.3", "at most three numbers");
      Assert (Packaging.Leading_Version ("2rc1") = "2", "numbers only");
      Assert (Packaging.Leading_Version ("1.") = "1", "trailing dot dropped");
      Assert (Packaging.Leading_Version ("dev") = "0", "no numbers at all");
      Assert (Packaging.Windows_File_Version ("0.1.0-dev-abc1234") = "0.1.0.0", "four numbers");
      Assert (Packaging.Windows_File_Version ("3") = "3.0.0.0", "padded");
      declare
         Manifest : constant String :=
           "name = ""demo""" & LF & "maintainers = [""A <a@example.org>"", ""B""]" & LF
           & "licenses =   ""MIT OR Apache-2.0""" & LF & "version = 3" & LF
           & "[[depends-on]]" & LF & "website = ""https://not-top-level""" & LF;
      begin
         Assert (Packaging.Manifest_Value (Manifest, "name") = "demo", "plain string");
         Assert (Packaging.Manifest_Value (Manifest, "maintainers") = "A <a@example.org>", "first of an array");
         Assert (Packaging.Manifest_Value (Manifest, "licenses") = "MIT OR Apache-2.0", "spaces before value");
         Assert (Packaging.Manifest_Value (Manifest, "version") = "", "not a string");
         Assert (Packaging.Manifest_Value (Manifest, "website") = "", "only the top level");
         Assert (Packaging.Manifest_Value (Manifest, "name2") = "", "missing key");
      end;
   end Run_Test;

   overriding function Name (Item : Linux_Package_Test) return AUnit.Message_String is
      pragma Unreferenced (Item);
   begin
      return AUnit.Format ("Packaging Linux packages");
   end Name;

   overriding procedure Run_Test (Item : in out Linux_Package_Test) is
      pragma Unreferenced (Item);
      Shlibdeps : constant String :=
        "dpkg-shlibdeps: warning: something" & LF
        & "shlibs:Depends=libc6 (>= 2.38), libglfw3 (>= 3.3) | libglfw3-wayland (>= 3.3), libvulkan1" & LF;
      Objdump : constant String :=
        "Dynamic Section:" & LF
        & "  NEEDED               libglfw.so.3" & LF
        & "  NEEDED               libc.so.6" & LF
        & "  NEEDED               libglfw.so.3" & LF
        & "  SONAME               ignored.so" & LF;
      Deb : constant Packaging.Dependency_List := Packaging.Shared_Library_Dependencies (Shlibdeps);
      Rpm : constant Packaging.Dependency_List := Packaging.Needed_Libraries (Objdump);
      Files : constant Project_Tools.Files.Path_List :=
        [+"/stage/bin/demo", +"/stage/share/demo/catalog", +"/stage/README.md"];
      Config : constant String :=
        Packaging.Nfpm_Configuration
          (App            => Sample,
           Version        => "0.1.0",
           Staged         => "/stage/",
           Staged_Files   => Files,
           Extras         => [1 => (Source => +"pkg/demo.desktop",
                                    Destination => +"/usr/share/applications/demo.desktop")],
           Deb_Depends    => Deb,
           Deb_Recommends => [1 => +"fonts-dejavu-core | fonts-noto-core"],
           Rpm_Depends    => Rpm,
           Rpm_Recommends => Packaging.No_Dependencies);
   begin
      Assert (Deb'Length = 3, "one relation per comma");
      Assert (To_String (Deb (2)) = "libglfw3 (>= 3.3) | libglfw3-wayland (>= 3.3)", "alternatives kept");
      Assert (To_String (Deb (3)) = "libvulkan1", "last relation");
      Assert (Packaging.Shared_Library_Dependencies ("nothing" & LF)'Length = 0, "no Depends line");
      Assert (Rpm'Length = 2, "NEEDED entries without repeats");
      Assert (To_String (Rpm (1)) = "libglfw.so.3()(64bit)", "soname, 64-bit");
      Assert (To_String (Rpm (2)) = "libc.so.6()(64bit)", "in order");

      Assert (Has (Config, "name: ""demo""" & LF), "package name");
      Assert (Has (Config, "version: ""0.1.0""" & LF), "version");
      Assert (Has (Config, "description: |-" & LF & "  A demonstration" & LF & "  First line." & LF & LF
                   & "  Second ""quoted"" paragraph." & LF),
              "summary then description, blank lines kept");
      Assert (Has (Config, "src: ""/stage/bin/demo""" & LF & "    dst: ""/opt/demo/bin/demo""" & LF
                   & "    file_info:" & LF & "      mode: 0755"),
              "program executable under /opt");
      Assert (Has (Config, "dst: ""/opt/demo/share/demo/catalog""" & LF & "    file_info:" & LF
                   & "      mode: 0644"),
              "data under /opt, not executable");
      Assert (Has (Config, "dst: ""/usr/share/doc/demo/README.md"""), "root documents in doc");
      Assert (Has (Config, "src: ""/opt/demo/bin/demo""" & LF & "    dst: ""/usr/bin/demo""" & LF
                   & "    type: symlink"),
              "program on PATH");
      Assert (Has (Config, "dst: ""/usr/share/applications/demo.desktop"""), "extra file");
      Assert (not Has (Config, "/usr/bin/demo-desktop"), "no other program unless named");
      Assert (not Has (Packaging.Nfpm_Configuration
                         (Sample, "0.1.0", "/stage", Files, Packaging.No_Extra_Files, Deb,
                          Packaging.No_Dependencies, Rpm, Packaging.No_Dependencies, On_Path => False),
                       "/usr/bin/"),
              "off PATH: no /usr/bin link at all");
      declare
         Renamed : constant String :=
           Packaging.Nfpm_Configuration
             (Sample, "0.1.0", "/stage", Files, Packaging.No_Extra_Files, Deb,
              Packaging.No_Dependencies, Rpm, Packaging.No_Dependencies, Package_Name => "bracke-demo");
      begin
         Assert (Has (Renamed, "name: ""bracke-demo"""), "the package takes Package_Name");
         Assert (Has (Renamed, "/usr/share/doc/bracke-demo/"), "its documentation folder too");
         Assert (Has (Renamed, "/opt/demo/bin/demo"), "the program keeps its own name and folder");
         Assert (Has (Renamed, "/usr/bin/demo"""), "and its PATH link");
      end;
      declare
         Both : constant String :=
           Packaging.Nfpm_Configuration
             (Sample, "0.1.0", "/stage", [+"/stage/bin/demo", +"/stage/bin/demo-desktop"],
              Packaging.No_Extra_Files, Deb, Packaging.No_Dependencies, Rpm, Packaging.No_Dependencies,
              Other_Programs => [1 => +"demo-desktop"]);
      begin
         Assert (Has (Both, "src: ""/opt/demo/bin/demo""" & LF & "    dst: ""/usr/bin/demo""" & LF
                      & "    type: symlink"),
                 "the program still on PATH");
         Assert (Has (Both, "src: ""/opt/demo/bin/demo-desktop""" & LF & "    dst: ""/usr/bin/demo-desktop"""
                      & LF & "    type: symlink"),
                 "the other program on PATH too");
      end;
      Assert (Has (Config, "  deb:" & LF & "    depends:" & LF & "      - ""libc6 (>= 2.38)"""), "deb depends");
      Assert (Has (Config, "    recommends:" & LF & "      - ""fonts-dejavu-core | fonts-noto-core"""),
              "deb recommends");
      Assert (Has (Config, "  rpm:" & LF & "    depends:" & LF & "      - ""libglfw.so.3()(64bit)"""),
              "rpm depends");

      declare
         Raised : Boolean := False;
      begin
         begin
            declare
               Outside : constant String :=
                 Packaging.Nfpm_Configuration
                   (Sample, "0.1.0", "/stage", [1 => +"/elsewhere/file"], Packaging.No_Extra_Files,
                    Deb, Packaging.No_Dependencies, Rpm, Packaging.No_Dependencies);
            begin
               Raised := Outside = "";
            end;
         exception
            when Packaging.Packaging_Error =>
               Raised := True;
         end;
         Assert (Raised, "a file outside the staged tree is refused");
      end;
   end Run_Test;

   overriding function Name (Item : Mac_Bundle_Test) return AUnit.Message_String is
      pragma Unreferenced (Item);
   begin
      return AUnit.Format ("Packaging macOS bundle");
   end Name;

   overriding procedure Run_Test (Item : in out Mac_Bundle_Test) is
      pragma Unreferenced (Item);
      App : Packaging.Application := Sample;
      Manifest : constant String :=
        "{" & LF & "  ""file_format_version"": ""1.0.0""," & LF
        & "  ""ICD"": {" & LF & "    ""library_path"" : ""../../../lib/libMoltenVK.dylib""," & LF
        & "    ""api_version"": ""1.2.0""" & LF & "  }" & LF & "}" & LF;
      Rewritten : constant String := Packaging.With_Library_Path (Manifest, "../../../Frameworks/libMoltenVK.dylib");
   begin
      App.Display_Name := +"Demo & Co <beta>";
      declare
         Plist : constant String := Packaging.Info_Property_List (App, "0.1.0-dev-abc1234", "13.0");
      begin
         Assert (Has (Plist, "<key>CFBundleExecutable</key><string>demo</string>"), "executable");
         Assert (Has (Plist, "<key>CFBundleName</key><string>Demo &amp; Co &lt;beta&gt;</string>"), "escaped name");
         Assert (Has (Plist, "<key>CFBundleShortVersionString</key><string>0.1.0</string>"), "short version");
         Assert (Has (Plist, "<key>CFBundleVersion</key><string>0.1.0-dev-abc1234</string>"), "full version");
         Assert (Has (Plist, "<key>LSMinimumSystemVersion</key><string>13.0</string>"), "minimum macOS");
         Assert (Has (Plist, "<key>CFBundleIdentifier</key><string>dk.example.demo</string>"), "identifier");
         Assert (not Has (Plist, "CFBundleIconFile"), "no icon named when the app has none");
         Assert (not Has (Plist, "CFBundleDocumentTypes") and then not Has (Plist, "UTImportedTypeDeclarations"),
                 "no document types unless asked for");
         Assert (Has (Packaging.Info_Property_List (App, "1.0", "13.0", Opens => "demo-desktop"),
                      "<key>CFBundleExecutable</key><string>demo-desktop</string>"),
                 "the app starts the program it opens");
      end;
      declare
         Book : constant Packaging.Document_Types :=
           [1 => (Name => +"EPUB <book>", Content_Type => +"org.idpf.epub-container",
                  Conforms_To => +"public.zip-archive", Extension => +"epub", MIME_Type => +"application/epub+zip")];
         Plist : constant String := Packaging.Info_Property_List (Sample, "1.0", "13.0", Documents => Book);
      begin
         Assert (Has (Plist, "<key>CFBundleDocumentTypes</key>"), "document types declared");
         Assert (Has (Plist, "<key>CFBundleTypeName</key><string>EPUB &lt;book&gt;</string>"), "escaped type name");
         Assert (Has (Plist, "<key>CFBundleTypeRole</key><string>Viewer</string>"), "a viewer");
         Assert (Has (Plist, "<key>LSHandlerRank</key><string>Alternate</string>"), "never the default");
         Assert (Has (Plist, "<key>LSItemContentTypes</key><array><string>org.idpf.epub-container</string></array>"),
                 "by its uniform type");
         Assert (Has (Plist, "<key>UTTypeIdentifier</key><string>org.idpf.epub-container</string>"), "type imported");
         Assert (Has (Plist, "<key>UTTypeConformsTo</key><array><string>public.zip-archive</string></array>"),
                 "what it conforms to");
         Assert (Has (Plist, "<key>public.filename-extension</key><array><string>epub</string></array>"),
                 "its extension");
         Assert (Has (Plist, "<key>public.mime-type</key><array><string>application/epub+zip</string></array>"),
                 "its MIME type");
         Assert (Has (Plist, "</array>" & ASCII.LF & "</dict>" & ASCII.LF & "</plist>"), "inside the top dictionary");
      end;
      declare
         With_Icon : Packaging.Application := Sample;
      begin
         With_Icon.Mac_Icon := +"packaging/macos/demo.icns";
         Assert (Has (Packaging.Info_Property_List (With_Icon, "1.0", "13.0"),
                      "<key>CFBundleIconFile</key><string>demo.icns</string>"),
                 "the icon, by the name it has in Resources");
      end;
      Assert (Has (Rewritten, """library_path"" : ""../../../Frameworks/libMoltenVK.dylib"","),
              "library path replaced in place");
      Assert (Has (Rewritten, """api_version"": ""1.2.0"""), "the rest kept");
      Assert (not Has (Rewritten, "lib/libMoltenVK"), "old path gone");
      declare
         Raised : Boolean := False;
      begin
         begin
            Raised := Packaging.With_Library_Path ("{}", "x") = "";
         exception
            when Packaging.Packaging_Error =>
               Raised := True;
         end;
         Assert (Raised, "a manifest without library_path is refused");
      end;
   end Run_Test;

   overriding function Name (Item : Link_Safe_Cleanup_Test) return AUnit.Message_String is
      pragma Unreferenced (Item);
   begin
      return AUnit.Format ("Packaging cleanup keeps what a link points at");
   end Name;

   --  The .dmg's work folder holds a link to /Applications. It is removed with
   --  Project_Tools.Files.Delete_Tree, which must take the link and leave its
   --  target -- Ada.Directories.Delete_Tree empties the target.
   overriding procedure Run_Test (Item : in out Link_Safe_Cleanup_Test) is
      pragma Unreferenced (Item);
      Root    : constant String := Project_Tools.Files.Join (Project_Tools.Files.Temp_Dir, "pt-link-cleanup");
      Outside : constant String := Project_Tools.Files.Join (Root, "outside");
      Work    : constant String := Project_Tools.Files.Join (Root, "work");
      Kept    : constant String := Project_Tools.Files.Join (Outside, "keep.txt");
      Ln      : constant String := Project_Tools.Processes.Locate_Command ("ln");
   begin
      if Ln = "" then
         --  No ln (Windows): nothing here makes such a link.
         return;
      end if;
      Project_Tools.Files.Delete_Tree (Root);
      Ada.Directories.Create_Path (Outside);
      Ada.Directories.Create_Path (Project_Tools.Files.Join (Work, "dmg"));
      Project_Tools.Files.Write_Text_File (Kept, "keep");
      Assert
        (Project_Tools.Processes.Run_Status
           ("ln", Root, Ln,
            Project_Tools.Processes.Arguments
              ([+"-s", +Outside, +Project_Tools.Files.Join (Work, "dmg/Applications")]),
            Quiet => True) = 0,
         "the link is made");
      Project_Tools.Files.Delete_Tree (Work);
      Assert (not Ada.Directories.Exists (Work), "the work folder is gone");
      Assert (Ada.Directories.Exists (Kept), "the link's target and its file are kept");
      Project_Tools.Files.Delete_Tree (Root);
   end Run_Test;

end Project_Tools_Test_Suite.Packaging_Tests;
