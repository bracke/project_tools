with Ada.Characters.Latin_1;
with Ada.Directories;
with Ada.Strings.Fixed;
with Ada.Text_IO;

with GNAT.OS_Lib;

with Project_Tools.Processes;
with Project_Tools.Text;

package body Project_Tools.Packaging is

   use Ada.Strings.Unbounded;

   package Processes renames Project_Tools.Processes;

   LF : constant Character := Ada.Characters.Latin_1.LF;

   function "+" (Item : String) return Unbounded_String renames To_Unbounded_String;

   ------------------------------------------------------------------------
   --  Text
   ------------------------------------------------------------------------

   function Is_Blank (Item : Character) return Boolean is
     (Item = ' ' or else Item = Ada.Characters.Latin_1.HT
      or else Item = Ada.Characters.Latin_1.CR or else Item = LF);

   function Trimmed (Text : String) return String is
      First : Positive := Text'First;
      Last  : Natural := Text'Last;
   begin
      while First <= Last and then Is_Blank (Text (First)) loop
         First := First + 1;
      end loop;
      while Last >= First and then Is_Blank (Text (Last)) loop
         Last := Last - 1;
      end loop;
      return Text (First .. Last);
   end Trimmed;

   --  Call Process with each line of Text, without its line end.
   procedure For_Each_Line (Text : String; Process : not null access procedure (Line : String)) is
      First : Positive := Text'First;
   begin
      for Index in Text'Range loop
         if Text (Index) = LF then
            Process (Trimmed (Text (First .. Index - 1)));
            First := Index + 1;
         end if;
      end loop;
      if First <= Text'Last then
         Process (Trimmed (Text (First .. Text'Last)));
      end if;
   end For_Each_Line;

   --  The Nth blank-separated word of Line, or "".
   function Word (Line : String; Nth : Positive) return String is
      Count : Natural := 0;
      Index : Natural := Line'First;
   begin
      while Index <= Line'Last loop
         while Index <= Line'Last and then Is_Blank (Line (Index)) loop
            Index := Index + 1;
         end loop;
         exit when Index > Line'Last;
         declare
            Start : constant Positive := Index;
         begin
            while Index <= Line'Last and then not Is_Blank (Line (Index)) loop
               Index := Index + 1;
            end loop;
            Count := Count + 1;
            if Count = Nth then
               return Line (Start .. Index - 1);
            end if;
         end;
      end loop;
      return "";
   end Word;

   --  The part of Path after its last separator.
   function Base_Name (Path : String) return String is
   begin
      for Index in reverse Path'Range loop
         if Path (Index) = '/' or else Path (Index) = '\' then
            return Path (Index + 1 .. Path'Last);
         end if;
      end loop;
      return Path;
   end Base_Name;

   function Without_Trailing_Separator (Path : String) return String is
     (if Path'Length > 1 and then (Path (Path'Last) = '/' or else Path (Path'Last) = '\')
      then Path (Path'First .. Path'Last - 1) else Path);

   function Join (Left, Right : String) return String is (Without_Trailing_Separator (Left) & "/" & Right);

   --  A double-quoted YAML scalar.
   function Quoted (Text : String) return String is
      Result : Unbounded_String := +"""";
   begin
      for Item of Text loop
         if Item = '"' or else Item = '\' then
            Append (Result, '\');
         end if;
         Append (Result, Item);
      end loop;
      Append (Result, '"');
      return To_String (Result);
   end Quoted;

   --  Text with &, < and > written as XML entities.
   function Xml_Text (Text : String) return String is
      Result : Unbounded_String;
   begin
      for Item of Text loop
         case Item is
            when '&'    => Append (Result, "&amp;");
            when '<'    => Append (Result, "&lt;");
            when '>'    => Append (Result, "&gt;");
            when others => Append (Result, Item);
         end case;
      end loop;
      return To_String (Result);
   end Xml_Text;

   function Manifest_Value (Manifest : String; Key : String) return String is
      Result : Unbounded_String;
      Done   : Boolean := False;

      procedure Each (Line : String) is
         Rest  : Natural;
         Open  : Natural;
         Close : Natural;
      begin
         if Done then
            return;
         elsif Line'Length > 0 and then Line (Line'First) = '[' then
            --  The top level ends at the first table.
            Done := True;
            return;
         elsif not Project_Tools.Text.Starts_With (Line, Key) then
            return;
         end if;
         Rest := Line'First + Key'Length;
         while Rest <= Line'Last and then Is_Blank (Line (Rest)) loop
            Rest := Rest + 1;
         end loop;
         if Rest > Line'Last or else Line (Rest) /= '=' then
            return;
         end if;
         Rest := Rest + 1;
         while Rest <= Line'Last and then (Is_Blank (Line (Rest)) or else Line (Rest) = '[') loop
            Rest := Rest + 1;
         end loop;
         if Rest > Line'Last or else Line (Rest) /= '"' then
            Done := True;
            return;
         end if;
         Open := Rest;
         Close := Project_Tools.Text.Index_From (Line, """", Open + 1);
         if Close /= 0 then
            Result := +Line (Open + 1 .. Close - 1);
         end if;
         Done := True;
      end Each;
   begin
      For_Each_Line (Manifest, Each'Access);
      return To_String (Result);
   end Manifest_Value;

   ------------------------------------------------------------------------
   --  Versions
   ------------------------------------------------------------------------

   function Is_Digit (Item : Character) return Boolean is (Item in '0' .. '9');

   function Leading_Version (Version : String) return String is
      Last : Natural := Version'First - 1;
      Dots : Natural := 0;
   begin
      for Index in Version'Range loop
         if Is_Digit (Version (Index)) then
            Last := Index;
         elsif Version (Index) = '.'
           and then Dots < 2
           and then Index > Version'First and then Is_Digit (Version (Index - 1))
           and then Index < Version'Last and then Is_Digit (Version (Index + 1))
         then
            Dots := Dots + 1;
         else
            exit;
         end if;
      end loop;
      return (if Last < Version'First then "0" else Version (Version'First .. Last));
   end Leading_Version;

   function Windows_File_Version (Version : String) return String is
      Result : Unbounded_String := +Leading_Version (Version);
   begin
      while Project_Tools.Text.Count (To_String (Result), ".") < 3 loop
         Append (Result, ".0");
      end loop;
      return To_String (Result);
   end Windows_File_Version;

   ------------------------------------------------------------------------
   --  Linux
   ------------------------------------------------------------------------

   function Nfpm_Configuration
     (App             : Application;
      Version         : String;
      Staged          : String;
      Staged_Files    : Project_Tools.Files.Path_List;
      Extras          : Extra_Files;
      Deb_Depends     : Dependency_List;
      Deb_Recommends  : Dependency_List;
      Rpm_Depends     : Dependency_List;
      Rpm_Recommends  : Dependency_List;
      Other_Programs  : Dependency_List := No_Dependencies;
      On_Path         : Boolean := True;
      Package_Name    : String := "")
      return String
   is
      Program : constant String := To_String (App.Program);
      Installed_As : constant String := (if Package_Name = "" then Program else Package_Name);
      Root    : constant String := Without_Trailing_Separator (Staged);
      Result  : Unbounded_String;

      procedure Line (Text : String) is
      begin
         Append (Result, Text & LF);
      end Line;

      procedure Content (Source, Destination, Mode : String) is
      begin
         Line ("  - src: " & Quoted (Source));
         Line ("    dst: " & Quoted (Destination));
         Line ("    file_info:");
         Line ("      mode: " & Mode);
      end Content;

      procedure Description_Line (Text : String) is
      begin
         Line ((if Text = "" then "" else "  " & Text));
      end Description_Line;

      procedure Relations (Key : String; List : Dependency_List) is
      begin
         if List'Length > 0 then
            Line ("    " & Key & ":");
            for Item of List loop
               Line ("      - " & Quoted (To_String (Item)));
            end loop;
         end if;
      end Relations;
   begin
      Line ("name: " & Quoted (Installed_As));
      Line ("arch: amd64");
      Line ("platform: linux");
      Line ("version: " & Quoted (Version));
      Line ("section: " & Quoted (To_String (App.Deb_Section)));
      Line ("priority: optional");
      Line ("maintainer: " & Quoted (To_String (App.Maintainer)));
      Line ("homepage: " & Quoted (To_String (App.Homepage)));
      Line ("license: " & Quoted (To_String (App.License)));
      --  A .deb takes the first line as its synopsis.
      Line ("description: |-");
      Description_Line (To_String (App.Summary));
      For_Each_Line (To_String (App.Description), Description_Line'Access);
      Line ("contents:");
      for Item of Staged_Files loop
         declare
            Path : constant String := To_String (Item);
         begin
            if not Project_Tools.Text.Starts_With (Path, Root & "/") then
               raise Packaging_Error with Path & " is not below the staged tree " & Root;
            end if;
            declare
               Relative : constant String := Path (Path'First + Root'Length + 1 .. Path'Last);
            begin
               if Project_Tools.Text.Starts_With (Relative, "bin/") then
                  Content (Path, "/opt/" & Program & "/" & Relative, "0755");
               elsif Project_Tools.Text.Contains (Relative, "/") then
                  Content (Path, "/opt/" & Program & "/" & Relative, "0644");
               else
                  Content (Path, "/usr/share/doc/" & Installed_As & "/" & Relative, "0644");
               end if;
            end;
         end;
      end loop;
      if On_Path then
         Line ("  - src: " & Quoted ("/opt/" & Program & "/bin/" & Program));
         Line ("    dst: " & Quoted ("/usr/bin/" & Program));
         Line ("    type: symlink");
      end if;
      for Other of Other_Programs loop
         Line ("  - src: " & Quoted ("/opt/" & Program & "/bin/" & To_String (Other)));
         Line ("    dst: " & Quoted ("/usr/bin/" & To_String (Other)));
         Line ("    type: symlink");
      end loop;
      for Item of Extras loop
         Content (To_String (Item.Source), To_String (Item.Destination), "0644");
      end loop;
      Line ("overrides:");
      Line ("  deb:");
      Relations ("depends", Deb_Depends);
      Relations ("recommends", Deb_Recommends);
      Line ("  rpm:");
      Relations ("depends", Rpm_Depends);
      Relations ("recommends", Rpm_Recommends);
      return To_String (Result);
   end Nfpm_Configuration;

   function Shared_Library_Dependencies (Shlibdeps_Output : String) return Dependency_List is
      Key    : constant String := "shlibs:Depends=";
      Result : Unbounded_String;
      Found  : Boolean := False;

      procedure Each (Line : String) is
      begin
         if not Found and then Project_Tools.Text.Starts_With (Line, Key) then
            Result := +Line (Line'First + Key'Length .. Line'Last);
            Found := True;
         end if;
      end Each;
   begin
      For_Each_Line (Shlibdeps_Output, Each'Access);
      if not Found or else Trimmed (To_String (Result)) = "" then
         return No_Dependencies;
      end if;
      declare
         Value : constant String := To_String (Result);
         Count : constant Positive := Project_Tools.Text.Count (Value, ",") + 1;
         List  : Dependency_List (1 .. Count);
         First : Positive := Value'First;
         Next  : Positive := 1;
      begin
         for Index in Value'Range loop
            if Value (Index) = ',' then
               List (Next) := +Trimmed (Value (First .. Index - 1));
               Next := Next + 1;
               First := Index + 1;
            end if;
         end loop;
         List (Next) := +Trimmed (Value (First .. Value'Last));
         return List;
      end;
   end Shared_Library_Dependencies;

   function Needed_Libraries (Objdump_Output : String) return Dependency_List is
      Names : Unbounded_String;
      Count : Natural := 0;

      procedure Each (Line : String) is
         Name : constant String := Word (Line, 2) & "()(64bit)";
      begin
         if Word (Line, 1) = "NEEDED" and then Word (Line, 2) /= ""
           and then not Project_Tools.Text.Contains (To_String (Names), LF & Name & LF)
         then
            if Count = 0 then
               Append (Names, LF);
            end if;
            Append (Names, Name & LF);
            Count := Count + 1;
         end if;
      end Each;
   begin
      For_Each_Line (Objdump_Output, Each'Access);
      declare
         List : Dependency_List (1 .. Count);
         Next : Positive := 1;

         procedure Keep (Line : String) is
         begin
            if Line /= "" then
               List (Next) := +Line;
               Next := Next + 1;
            end if;
         end Keep;
      begin
         For_Each_Line (To_String (Names), Keep'Access);
         return List;
      end;
   end Needed_Libraries;

   ------------------------------------------------------------------------
   --  macOS
   ------------------------------------------------------------------------

   function Info_Property_List
     (App             : Application;
      Version         : String;
      Minimum_Version : String;
      Opens           : String := "";
      Documents       : Document_Types := No_Documents)
      return String
   is
      Result : Unbounded_String;

      procedure Line (Text : String) is
      begin
         Append (Result, Text & LF);
      end Line;

      procedure Entry_Of (Key, Value : String) is
      begin
         Line ("  <key>" & Key & "</key><string>" & Xml_Text (Value) & "</string>");
      end Entry_Of;
   begin
      Line ("<?xml version=""1.0"" encoding=""UTF-8""?>");
      Line ("<!DOCTYPE plist PUBLIC ""-//Apple//DTD PLIST 1.0//EN"" "
            & """http://www.apple.com/DTDs/PropertyList-1.0.dtd"">");
      Line ("<plist version=""1.0"">");
      Line ("<dict>");
      Entry_Of ("CFBundleDevelopmentRegion", "en");
      Entry_Of ("CFBundleDisplayName", To_String (App.Display_Name));
      Entry_Of ("CFBundleExecutable", (if Opens = "" then To_String (App.Program) else Opens));
      if Length (App.Mac_Icon) > 0 then
         Entry_Of ("CFBundleIconFile", To_String (App.Program) & ".icns");
      end if;
      Entry_Of ("CFBundleIdentifier", To_String (App.Identifier));
      Entry_Of ("CFBundleInfoDictionaryVersion", "6.0");
      Entry_Of ("CFBundleName", To_String (App.Display_Name));
      Entry_Of ("CFBundlePackageType", "APPL");
      Entry_Of ("CFBundleShortVersionString", Leading_Version (Version));
      Entry_Of ("CFBundleVersion", Version);
      Entry_Of ("LSApplicationCategoryType", To_String (App.Mac_Category));
      Entry_Of ("LSMinimumSystemVersion", Minimum_Version);
      Line ("  <key>NSHighResolutionCapable</key><true/>");
      if Documents'Length > 0 then
         Line ("  <key>CFBundleDocumentTypes</key>");
         Line ("  <array>");
         for Kind of Documents loop
            Line ("    <dict>");
            Line ("      <key>CFBundleTypeName</key><string>" & Xml_Text (To_String (Kind.Name)) & "</string>");
            Line ("      <key>CFBundleTypeRole</key><string>Viewer</string>");
            Line ("      <key>LSHandlerRank</key><string>Alternate</string>");
            Line ("      <key>LSItemContentTypes</key><array><string>" & Xml_Text (To_String (Kind.Content_Type))
                  & "</string></array>");
            Line ("    </dict>");
         end loop;
         Line ("  </array>");
         Line ("  <key>UTImportedTypeDeclarations</key>");
         Line ("  <array>");
         for Kind of Documents loop
            Line ("    <dict>");
            Line ("      <key>UTTypeIdentifier</key><string>" & Xml_Text (To_String (Kind.Content_Type)) & "</string>");
            Line ("      <key>UTTypeDescription</key><string>" & Xml_Text (To_String (Kind.Name)) & "</string>");
            Line ("      <key>UTTypeConformsTo</key><array><string>" & Xml_Text (To_String (Kind.Conforms_To))
                  & "</string></array>");
            Line ("      <key>UTTypeTagSpecification</key>");
            Line ("      <dict>");
            Line ("        <key>public.filename-extension</key><array><string>"
                  & Xml_Text (To_String (Kind.Extension)) & "</string></array>");
            Line ("        <key>public.mime-type</key><array><string>" & Xml_Text (To_String (Kind.MIME_Type))
                  & "</string></array>");
            Line ("      </dict>");
            Line ("    </dict>");
         end loop;
         Line ("  </array>");
      end if;
      Line ("</dict>");
      Line ("</plist>");
      return To_String (Result);
   end Info_Property_List;

   function With_Library_Path (Manifest : String; Library_Path : String) return String is
      Key   : constant Natural := Project_Tools.Text.Index (Manifest, """library_path""");
      Colon : Natural;
      Open  : Natural := 0;
      Close : Natural := 0;
   begin
      if Key = 0 then
         raise Packaging_Error with "the driver manifest names no library_path";
      end if;
      Colon := Project_Tools.Text.Index_From (Manifest, ":", Key + 14);
      if Colon /= 0 then
         Open := Project_Tools.Text.Index_From (Manifest, """", Colon + 1);
      end if;
      if Open /= 0 then
         Close := Open + 1;
         while Close <= Manifest'Last
           and then (Manifest (Close) /= '"' or else Manifest (Close - 1) = '\')
         loop
            Close := Close + 1;
         end loop;
      end if;
      if Open = 0 or else Close > Manifest'Last then
         raise Packaging_Error with "the driver manifest's library_path is not a string";
      end if;
      declare
         Escaped : constant String := Quoted (Library_Path);
      begin
         return Manifest (Manifest'First .. Open - 1) & Escaped & Manifest (Close + 1 .. Manifest'Last);
      end;
   end With_Library_Path;

   ------------------------------------------------------------------------
   --  Running the tools
   ------------------------------------------------------------------------

   function Command (Name : String) return String is
      Path : constant String := Processes.Locate_Command (Name);
   begin
      if Path = "" then
         raise Packaging_Error with Name & " was not found on PATH";
      end if;
      return Path;
   end Command;

   function Arguments (Items : Processes.Argument_Items) return Processes.Argument_Vectors.Vector
     renames Processes.Arguments;

   --  Run Program (a full path) in Dir; Packaging_Error unless it succeeds.
   procedure Run_Program
     (Label   : String;
      Program : String;
      Args    : Processes.Argument_Vectors.Vector;
      Dir     : String := ".")
   is
      Status : constant Integer := Processes.Run_Status (Label, Dir, Program, Args, Quiet => True);
   begin
      if Status /= 0 then
         raise Packaging_Error with Label & " failed (exit status" & Status'Image & ")";
      end if;
   end Run_Program;

   --  Run the command Name from PATH in Dir; Packaging_Error unless it succeeds.
   procedure Run
     (Name : String;
      Args : Processes.Argument_Vectors.Vector;
      Dir  : String := ".") is
   begin
      Run_Program (Name, Command (Name), Args, Dir);
   end Run;

   --  Run hdiutil, again after a pause when it fails: on a busy Mac (a CI
   --  runner most of all) it fails now and then with "Resource busy" while
   --  the disk-image service is still busy with an earlier image, and the
   --  same command then succeeds. Packaging_Error after the last attempt.
   procedure Run_Hdiutil (Args : Processes.Argument_Vectors.Vector) is
      Attempts : constant := 5;
   begin
      for Attempt in 1 .. Attempts loop
         declare
            Status : constant Integer :=
              Processes.Run_Status ("hdiutil", ".", Command ("hdiutil"), Args, Quiet => True);
         begin
            if Status = 0 then
               return;
            elsif Attempt = Attempts then
               raise Packaging_Error with
                 "hdiutil failed (exit status" & Status'Image & ") after" & Attempts'Image & " attempts";
            end if;
            Ada.Text_IO.Put_Line
              ("hdiutil failed (exit status" & Status'Image & "); trying again, attempt"
               & Natural'Image (Attempt + 1) & " of" & Attempts'Image);
            delay Duration (5 * Attempt);
         end;
      end loop;
   end Run_Hdiutil;

   --  Attach the disk image Image at Mount_Point, trying again as Run_Hdiutil
   --  does, and return the whole disk's device (/dev/diskN): what Detach_Disk
   --  ejects, since the mount point is gone once a detach has unmounted it.
   function Attach_Disk (Image, Mount_Point : String) return String is
      Attempts : constant := 5;
   begin
      for Attempt in 1 .. Attempts loop
         declare
            Output : Unbounded_String;
            Status : constant Integer :=
              Processes.Run_Status
                ("hdiutil", ".", Command ("hdiutil"),
                 Arguments ([+"attach", +Image, +"-nobrowse", +"-noautoopen", +"-mountpoint", +Mount_Point]),
                 Output, Quiet => True);
            Text  : constant String := To_String (Output);
            First : constant Natural := Ada.Strings.Fixed.Index (Text, "/dev/disk");
         begin
            if Status = 0 and then First > 0 then
               declare
                  Last : Natural := First;
               begin
                  while Last < Text'Last
                    and then Text (Last + 1) not in ' ' | ASCII.HT | ASCII.LF | ASCII.CR
                  loop
                     Last := Last + 1;
                  end loop;
                  return Text (First .. Last);
               end;
            elsif Attempt = Attempts then
               raise Packaging_Error with
                 "hdiutil attach failed (exit status" & Status'Image & ") after" & Attempts'Image & " attempts";
            end if;
            Ada.Text_IO.Put_Line ("hdiutil attach failed; trying again");
            delay Duration (5 * Attempt);
         end;
      end loop;
      raise Packaging_Error with "hdiutil attach failed";
   end Attach_Disk;

   --  Eject the disk Device, trying again with -force when the disk-image
   --  service answers "Resource busy": that answer can come after the
   --  volume is already unmounted, so the device, not the mount point, is
   --  what a second attempt names.
   procedure Detach_Disk (Device : String) is
      Attempts : constant := 5;
   begin
      for Attempt in 1 .. Attempts loop
         declare
            Status : constant Integer :=
              Processes.Run_Status
                ("hdiutil", ".", Command ("hdiutil"),
                 (if Attempt = 1 then Arguments ([+"detach", +Device])
                  else Arguments ([+"detach", +"-force", +Device])),
                 Quiet => True);
         begin
            if Status = 0 then
               return;
            elsif Attempt = Attempts then
               raise Packaging_Error with
                 "hdiutil detach " & Device & " failed (exit status" & Status'Image & ") after"
                 & Attempts'Image & " attempts";
            end if;
            Ada.Text_IO.Put_Line ("hdiutil detach " & Device & " failed; trying again with -force");
            delay Duration (5 * Attempt);
         end;
      end loop;
   end Detach_Disk;

   --  What the command Name from PATH prints, run in Dir.
   function Output_Of
     (Name : String;
      Args : Processes.Argument_Vectors.Vector;
      Dir  : String := ".")
      return String
   is
      Output : Unbounded_String;
      Status : constant Integer :=
        Processes.Run_Status (Name, Dir, Command (Name), Args, Output, Quiet => True);
   begin
      if Status /= 0 then
         raise Packaging_Error with Name & " failed (exit status" & Status'Image & ")";
      end if;
      return To_String (Output);
   end Output_Of;

   --  Delete a work folder without following the symbolic links in it: the
   --  .dmg's folder holds a link to /Applications, and
   --  Ada.Directories.Delete_Tree descends through a link and deletes what it
   --  points at. Project_Tools.Files.Delete_Tree removes a link, never its
   --  target.
   procedure Remove_Folder (Folder : String) is
   begin
      Project_Tools.Files.Delete_Tree (Folder);
   end Remove_Folder;

   --  A new, empty working folder for one build.
   function Fresh_Work_Folder (Name : String) return String is
      Folder : constant String :=
        Join (Project_Tools.Files.Temp_Dir,
              "project_tools-packaging-" & Name & "-"
              & Trimmed (Integer'Image (GNAT.OS_Lib.Pid_To_Integer (GNAT.OS_Lib.Current_Process_Id))));
   begin
      Remove_Folder (Folder);
      Ada.Directories.Create_Path (Folder);
      return Folder;
   end Fresh_Work_Folder;

   function Full (Path : String) return String is
     (Without_Trailing_Separator (Ada.Directories.Full_Name (Path)));

   ------------------------------------------------------------------------
   --  Builders
   ------------------------------------------------------------------------

   procedure Build_Linux_Packages
     (App            : Application;
      Staged         : String;
      Version        : String;
      Output_Dir     : String;
      Extras         : Extra_Files := No_Extra_Files;
      Deb_Recommends : Dependency_List := No_Dependencies;
      Rpm_Recommends : Dependency_List := No_Dependencies;
      Other_Programs : Dependency_List := No_Dependencies;
      On_Path        : Boolean := True;
      Package_Name   : String := "")
   is
      Program  : constant String := To_String (App.Program);
      Installed_As : constant String := (if Package_Name = "" then Program else Package_Name);
      Root     : constant String := Full (Staged);
      Programs : constant Dependency_List := +Program & Other_Programs;
      Work     : constant String := Fresh_Work_Folder (Program);
      Each_Tree : Processes.Argument_Vectors.Vector;
      Dumps     : Unbounded_String;
   begin
      for Name of Programs loop
         if not Project_Tools.Files.File_Exists (Join (Root, "bin/" & To_String (Name))) then
            raise Packaging_Error with "the staged tree has no " & Join (Root, "bin/" & To_String (Name));
         end if;
      end loop;

      --  dpkg-shlibdeps reads a debian/control; a minimal one is enough for
      --  it to name the packages behind each library the program loads. It
      --  is given a copy of the program inside a package build tree (the
      --  DEBIAN folder), which is how it resolves the $ORIGIN in the
      --  program's RPATH instead of warning about it for every library.
      Ada.Directories.Create_Path (Join (Work, "shlibs/debian"));
      Ada.Directories.Create_Path (Join (Work, "shlibs/tree/DEBIAN"));
      Ada.Directories.Create_Path (Join (Work, "shlibs/tree/bin"));
      Each_Tree.Append (+"-O");
      Each_Tree.Append (+"--warnings=0");
      for Name of Programs loop
         Ada.Directories.Copy_File
           (Join (Root, "bin/" & To_String (Name)), Join (Work, "shlibs/tree/bin/" & To_String (Name)));
         Each_Tree.Append (+("-etree/bin/" & To_String (Name)));
         Append (Dumps, Output_Of ("objdump", Arguments ([+"-p", +Join (Root, "bin/" & To_String (Name))])));
      end loop;
      Project_Tools.Files.Write_Text_File
        (Join (Work, "shlibs/debian/control"),
         "Source: " & Program & LF & LF & "Package: " & Program & LF & "Architecture: any" & LF);
      declare
         Deb_Depends : constant Dependency_List :=
           Shared_Library_Dependencies (Output_Of ("dpkg-shlibdeps", Each_Tree, Join (Work, "shlibs")));
         --  One list over every program's NEEDED entries, each named once.
         Rpm_Depends : constant Dependency_List := Needed_Libraries (To_String (Dumps));
         Configuration : constant String := Join (Work, "nfpm.yaml");
         Target        : constant String := Join (Full (Output_Dir), Installed_As & "-" & Version & "-linux-x86_64");
      begin
         if Deb_Depends'Length = 0 then
            raise Packaging_Error with "dpkg-shlibdeps named no dependency for " & Program;
         end if;
         Project_Tools.Files.Write_Text_File
           (Configuration,
            Nfpm_Configuration
              (App, Version, Root, Project_Tools.Files.List_Tree (Root), Extras,
               Deb_Depends, Deb_Recommends, Rpm_Depends, Rpm_Recommends, Other_Programs, On_Path, Package_Name));
         Ada.Directories.Create_Path (Output_Dir);
         for Format of Dependency_List'[+"deb", +"rpm"] loop
            Run ("nfpm",
                 Arguments ([+"package", +"--config", +Configuration, +"--packager", Format,
                             +"--target", +(Target & "." & To_String (Format))]));
            Ada.Text_IO.Put_Line ("wrote " & Target & "." & To_String (Format));
         end loop;
      end;
      Remove_Folder (Work);
   exception
      when others =>
         Remove_Folder (Work);
         raise;
   end Build_Linux_Packages;

   procedure Build_Mac_Disk_Image
     (App        : Application;
      Staged     : String;
      Version    : String;
      Output_Dir : String;
      Platform   : String;
      Opens      : String := "";
      Documents  : Document_Types := No_Documents)
   is
      Program    : constant String := To_String (App.Program);
      Root       : constant String := Full (Staged);
      Work       : constant String := Fresh_Work_Folder (Program);
      Image      : constant String := Join (Work, "dmg");
      Bundle_Dir : constant String := Join (Image, To_String (App.Display_Name) & ".app");
      Contents   : constant String := Join (Bundle_Dir, "Contents");
      Mac_OS     : constant String := Join (Contents, "MacOS");
      Frameworks : constant String := Join (Contents, "Frameworks");
      Drivers    : constant String := Join (Contents, "Resources/vulkan/icd.d");
      Executable : constant String := Join (Mac_OS, (if Opens = "" then Program else Opens));
      --  Every program the app holds: what is in MacOS and is no library.
      function Programs return Project_Tools.Files.Path_List is
        (Project_Tools.Files.List_Tree (Mac_OS));
      function Is_Program (Path : String) return Boolean is
        (not Project_Tools.Text.Ends_With (Path, ".dylib"));
      Brew       : constant String := Trimmed (Output_Of ("brew", Arguments ([+"--prefix"])));
      Loaded_As  : constant String := "@executable_path/../Frameworks/";

      function Real_Path (Path : String) return String is
        (GNAT.OS_Lib.Normalize_Pathname (Path, Resolve_Links => True));

      --  Copy Library into Frameworks as Base and give it its bundled name.
      procedure Take (Library, Base : String) is
         Target : constant String := Join (Frameworks, Base);
      begin
         Ada.Directories.Copy_File (Real_Path (Library), Target, "mode=overwrite");
         GNAT.OS_Lib.Set_Writable (Target);
         Run ("install_name_tool", Arguments ([+"-id", +(Loaded_As & Base), +Target]));
         Ada.Text_IO.Put_Line ("bundled " & Base);
      end Take;

      --  Bring every Homebrew library File loads into Frameworks, and point
      --  File at the copies; then the same for each copy.
      procedure Bundle (File : String) is
         Own    : constant String := Base_Name (File);
         Header : Boolean := True;

         procedure Each (Line : String) is
            Dependency : constant String := Word (Line, 1);
            Base       : constant String := Base_Name (Dependency);
            Source     : Unbounded_String;
         begin
            if Header then
               Header := False;
               return;
            elsif Dependency = "" or else Base = Own then
               return;
            elsif Project_Tools.Text.Starts_With (Dependency, Brew & "/") then
               Source := +Dependency;
            elsif Project_Tools.Text.Starts_With (Dependency, "@rpath/")
              and then Ada.Directories.Exists (Join (Brew, "lib/" & Base))
            then
               Source := +Join (Brew, "lib/" & Base);
            else
               return;
            end if;
            if not Ada.Directories.Exists (Join (Frameworks, Base)) then
               Take (To_String (Source), Base);
               Bundle (Join (Frameworks, Base));
            end if;
            Run ("install_name_tool", Arguments ([+"-change", +Dependency, +(Loaded_As & Base), +File]));
         end Each;
      begin
         For_Each_Line (Output_Of ("otool", Arguments ([+"-L", +File])), Each'Access);
      end Bundle;

      --  The libraries any Mach-O file in Folder still loads from Homebrew.
      function Homebrew_Loads (Folder : String) return String is
         Found : Unbounded_String;
      begin
         for Item of Project_Tools.Files.List_Tree (Folder) loop
            declare
               Header : Boolean := True;

               procedure Each (Line : String) is
               begin
                  if Header then
                     Header := False;
                  elsif Project_Tools.Text.Starts_With (Word (Line, 1), Brew & "/") then
                     Append (Found, To_String (Item) & ": " & Word (Line, 1) & LF);
                  end if;
               end Each;
            begin
               if Project_Tools.Text.Ends_With (To_String (Item), ".dylib")
                 or else Ada.Directories.Containing_Directory (To_String (Item)) = Mac_OS
               then
                  For_Each_Line (Output_Of ("otool", Arguments ([+"-L", Item])), Each'Access);
               end if;
            end;
         end loop;
         return To_String (Found);
      end Homebrew_Loads;

      --  The oldest macOS the program was built for, as it records it.
      function Minimum_System return String is
         Found : Unbounded_String;

         procedure Each (Line : String) is
         begin
            if Length (Found) = 0 and then Word (Line, 1) = "minos" then
               Found := +Word (Line, 2);
            end if;
         end Each;
      begin
         For_Each_Line (Output_Of ("otool", Arguments ([+"-l", +Executable])), Each'Access);
         return (if Length (Found) = 0 then "11.0" else To_String (Found));
      end Minimum_System;

      procedure Sign (Path : String) is
      begin
         Run ("codesign", Arguments ([+"--force", +"--sign", +"-", +Path]));
      end Sign;
   begin
      Ada.Directories.Create_Path (Mac_OS);
      Ada.Directories.Create_Path (Frameworks);
      Ada.Directories.Create_Path (Drivers);

      --  The program, any library the staged tree carries beside it (loaded
      --  from @executable_path), and the data.
      for Item of Project_Tools.Files.List_Tree (Join (Root, "bin")) loop
         Ada.Directories.Copy_File (To_String (Item), Join (Mac_OS, Base_Name (To_String (Item))), "mode=overwrite");
      end loop;
      for Required of Dependency_List'[+Program, +Base_Name (Executable)] loop
         if not Project_Tools.Files.File_Exists (Join (Mac_OS, To_String (Required))) then
            raise Packaging_Error with "the staged tree has no bin/" & To_String (Required);
         end if;
      end loop;
      for Item of Programs loop
         if Is_Program (To_String (Item)) then
            GNAT.OS_Lib.Set_Executable (To_String (Item));
         end if;
      end loop;
      Project_Tools.Files.Copy_Filtered_Tree
        (Join (Root, "share"), Join (Contents, "share"), Skip_Entries => [1 .. 0 => <>], Skip_Files => [1 .. 0 => <>]);
      --  The icon Finder, the Dock and Launchpad show (Info.plist names it),
      --  and the disk image's volume icon.
      if Length (App.Mac_Icon) > 0 then
         Ada.Directories.Create_Path (Join (Contents, "Resources"));
         Ada.Directories.Copy_File
           (To_String (App.Mac_Icon), Join (Contents, "Resources/" & Program & ".icns"), "mode=overwrite");
         Ada.Directories.Copy_File (To_String (App.Mac_Icon), Join (Image, ".VolumeIcon.icns"), "mode=overwrite");
      end if;

      for Item of Programs loop
         if Is_Program (To_String (Item)) then
            Bundle (To_String (Item));
         end if;
      end loop;

      --  MoltenVK is not linked but loaded by the Vulkan loader through its
      --  driver manifest: ship both, the manifest naming the copy relative
      --  to itself.
      declare
         Molten   : constant String := Trimmed (Output_Of ("brew", Arguments ([+"--prefix", +"molten-vk"])));
         Manifest : Unbounded_String;
      begin
         Take (Join (Molten, "lib/libMoltenVK.dylib"), "libMoltenVK.dylib");
         Bundle (Join (Frameworks, "libMoltenVK.dylib"));
         for Candidate of Dependency_List'
           [+"etc/vulkan/icd.d/MoltenVK_icd.json", +"share/vulkan/icd.d/MoltenVK_icd.json"]
         loop
            if Length (Manifest) = 0 and then Project_Tools.Files.File_Exists (Join (Molten, To_String (Candidate)))
            then
               Manifest := +Join (Molten, To_String (Candidate));
            end if;
         end loop;
         if Length (Manifest) = 0 then
            raise Packaging_Error with "MoltenVK's driver manifest was not found under " & Molten;
         end if;
         Project_Tools.Files.Write_Text_File
           (Join (Drivers, "MoltenVK_icd.json"),
            With_Library_Path
              (Project_Tools.Files.Read_Raw_File (To_String (Manifest)), "../../../Frameworks/libMoltenVK.dylib"));
      end;

      declare
         Left : constant String := Homebrew_Loads (Contents);
      begin
         if Left /= "" then
            raise Packaging_Error with "the app still loads libraries from Homebrew:" & LF & Left;
         end if;
      end;

      Project_Tools.Files.Write_Text_File
        (Join (Contents, "Info.plist"),
         Info_Property_List (App, Version, Minimum_System, Base_Name (Executable), Documents));
      Run ("plutil", Arguments ([+"-lint", +Join (Contents, "Info.plist")]));

      --  install_name_tool voided the signatures: sign inside out, each
      --  library, the program, then the bundle.
      for Item of Project_Tools.Files.List_Tree (Contents, "*.dylib") loop
         Sign (To_String (Item));
      end loop;
      for Item of Programs loop
         if Is_Program (To_String (Item)) and then To_String (Item) /= Executable then
            Sign (To_String (Item));
         end if;
      end loop;
      Sign (Executable);
      Sign (Bundle_Dir);
      Run ("codesign", Arguments ([+"--verify", +"--strict", +"--verbose=2", +Bundle_Dir]));

      Run_Program (Program & " --version", Join (Mac_OS, Program), Arguments ([+"--version"]));

      Run ("ln", Arguments ([+"-s", +"/Applications", +Join (Image, "Applications")]));
      Ada.Directories.Create_Path (Output_Dir);
      declare
         Target   : constant String := Join (Full (Output_Dir), Program & "-" & Version & "-" & Platform & ".dmg");
         Writable : constant String := Join (Work, "writable.dmg");
         Mounted  : constant String := Join (Work, "mounted");
         Attached : Boolean := False;
      begin
         --  Made writable first: a volume shows .VolumeIcon.icns only when its
         --  root carries Finder's custom-icon flag, which SetFile sets on the
         --  mounted volume. Then compressed into the image that ships.
         Run_Hdiutil (
              Arguments ([+"create", +"-volname", +(To_String (App.Display_Name) & " " & Version),
                          +"-srcfolder", +Image, +"-ov", +"-format", +"UDRW", +Writable]));
         if Length (App.Mac_Icon) > 0 then
            Ada.Directories.Create_Path (Mounted);
            declare
               Device : constant String := Attach_Disk (Writable, Mounted);
            begin
               Attached := True;
               Run ("SetFile", Arguments ([+"-a", +"C", +Mounted]));
               Detach_Disk (Device);
               Attached := False;
            exception
               when others =>
                  if Attached then
                     Detach_Disk (Device);
                  end if;
                  raise;
            end;
         end if;
         Run_Hdiutil (Arguments ([+"convert", +Writable, +"-format", +"UDZO", +"-ov", +"-o", +Target]));
         --  The link to /Applications goes first, so nothing that cleans up
         --  after this can reach through it.
         declare
            Removed : Boolean;
         begin
            GNAT.OS_Lib.Delete_File (Join (Image, "Applications"), Removed);
            if not Removed then
               raise Packaging_Error with "could not remove the image folder's link to /Applications";
            end if;
         end;
         Ada.Text_IO.Put_Line ("wrote " & Target);
      end;
      Remove_Folder (Work);
   exception
      when others =>
         Remove_Folder (Work);
         raise;
   end Build_Mac_Disk_Image;

   procedure Build_Windows_Installer
     (Script      : String;
      Staged      : String;
      Version     : String;
      Output_Dir  : String;
      Output_Name : String)
   is
      Default : constant String := "C:\Program Files (x86)\Inno Setup 6\ISCC.exe";
      On_Path : constant String := Processes.Locate_Command ("iscc");
      Compiler : constant String :=
        (if On_Path /= "" then On_Path
         elsif Project_Tools.Files.File_Exists (Default) then Default
         else "");
   begin
      if Compiler = "" then
         raise Packaging_Error with "Inno Setup's ISCC was found neither on PATH nor in " & Default;
      end if;
      Ada.Directories.Create_Path (Output_Dir);
      Run_Program
        ("ISCC",
         Compiler,
         Arguments ([+"/Qp",
                     +("/DAppVersion=" & Version),
                     +("/DNumericVersion=" & Windows_File_Version (Version)),
                     +("/DSourceDir=" & Ada.Directories.Full_Name (Staged)),
                     +("/DOutputDir=" & Ada.Directories.Full_Name (Output_Dir)),
                     +("/DOutputName=" & Output_Name),
                     +Ada.Directories.Full_Name (Script)]));
      Ada.Text_IO.Put_Line ("wrote " & Join (Ada.Directories.Full_Name (Output_Dir), Output_Name & ".exe"));
   end Build_Windows_Installer;

end Project_Tools.Packaging;
