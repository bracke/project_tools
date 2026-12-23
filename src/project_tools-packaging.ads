with Ada.Strings.Unbounded;

with Project_Tools.Files;

--  Installers for an application from its staged package tree: a .deb and an
--  .rpm (through nfpm), a macOS .app in a .dmg, and a Windows setup program
--  (through Inno Setup).
--
--  The mechanics live here; the project supplies the policy -- the
--  application's names and texts, what else its Linux packages install, the
--  Inno Setup script -- from its own tools crate. The staged tree is the one a
--  plain archive is made from: bin/PROGRAM, share/, and documents such as
--  README.md at its root. The program is expected to find share/ one level
--  above its own folder, which every layout below keeps.
--
--  Each builder runs the platform's own tools (nfpm, dpkg-shlibdeps and
--  objdump; otool, install_name_tool, codesign, plutil, hdiutil and brew;
--  ISCC) found on PATH, with no shell, and raises Packaging_Error naming what
--  failed.
package Project_Tools.Packaging is

   subtype Unbounded_String is Ada.Strings.Unbounded.Unbounded_String;

   Packaging_Error : exception;
   --  Raised by the builders, with a message naming the step that failed.

   type Application is record
      Program      : Unbounded_String;
      Display_Name : Unbounded_String;
      Identifier   : Unbounded_String;
      Summary      : Unbounded_String;
      Description  : Unbounded_String;
      Maintainer   : Unbounded_String;
      Homepage     : Unbounded_String;
      License      : Unbounded_String;
      Deb_Section  : Unbounded_String;
      Mac_Category : Unbounded_String;
      Mac_Icon     : Unbounded_String;
   end record;
   --  How the packages present an application. Program is the executable's
   --  and the packages' name ("files"); Display_Name the name people see
   --  ("Files", also the .app's); Identifier a reverse-DNS name
   --  ("dk.bracke.files"); Summary one line; Description plain text, lines
   --  separated by LF; Maintainer "Name <address>"; License an SPDX
   --  expression; Deb_Section a Debian section ("utils"); Mac_Category a
   --  LSApplicationCategoryType ("public.app-category.utilities"); Mac_Icon
   --  the .icns the .app and its disk image show, "" for macOS' generic one.

   type Extra_File is record
      Source      : Unbounded_String;
      Destination : Unbounded_String;
   end record;
   --  One file a Linux package installs besides the application's own tree,
   --  such as a desktop entry: Source where it is at build time, Destination
   --  its absolute path once installed.

   type Extra_Files is array (Positive range <>) of Extra_File;
   --  The extra files of a Linux package, in order.

   type Dependency_List is array (Positive range <>) of Unbounded_String;
   --  Package relations, each as the package format writes one
   --  ("libglfw3 (>= 3.3)", "fonts-dejavu-core | fonts-noto-core").

   No_Extra_Files   : constant Extra_Files (1 .. 0) := [others => <>];
   --  No extra files.

   No_Dependencies : constant Dependency_List (1 .. 0) := [others => <>];
   --  No relations.

   function Manifest_Value (Manifest : String; Key : String) return String;
   --  A top-level string of an Alire manifest, or the first string of a
   --  top-level array, so the packages can carry what alire.toml already
   --  says: Manifest_Value (Text, "maintainers") of
   --  maintainers = ["A <a@example.org>"] is "A <a@example.org>".
   --  @param Manifest The manifest's text.
   --  @param Key The key, at the start of a line before any [section].
   --  @return The value, or "" when the key is missing or not a string.

   function Leading_Version (Version : String) return String;
   --  The leading dotted numbers of Version, at most three: "0.1.0" of both
   --  "0.1.0" and "0.1.0-dev-abc1234", "2" of "2rc1". Used where a format
   --  takes numbers only, as a bundle's short version does.
   --  @param Version A package version.
   --  @return Its leading numbers, or "0" when it starts with none.

   function Windows_File_Version (Version : String) return String;
   --  Version as the four numbers a Windows file version is: the leading
   --  numbers, padded with zeros ("0.1.0-dev-abc1234" -> "0.1.0.0").
   --  @param Version A package version.
   --  @return Four dot-separated numbers.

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
      return String;
   --  The nfpm configuration both Linux packages are made from. Each file
   --  under Staged/bin and Staged/share installs below /opt/PROGRAM, the
   --  program and the rest of bin/ mode 0755 and everything else 0644; each
   --  file at Staged's root (README.md, licences) in /usr/share/doc/PACKAGE;
   --  /usr/bin/PROGRAM is a link to the program unless On_Path is False, and
   --  /usr/bin/NAME one to each of the Other_Programs; then the Extras, 0644.
   --  @param App The application.
   --  @param Version The package version, as nfpm reads it.
   --  @param Staged The staged tree's root.
   --  @param Staged_Files Every file under Staged, as full paths below it.
   --  @param Extras Further files to install.
   --  @param Deb_Depends The .deb's dependencies.
   --  @param Deb_Recommends The .deb's recommendations.
   --  @param Rpm_Depends The .rpm's requirements.
   --  @param Rpm_Recommends The .rpm's recommendations.
   --  @param Other_Programs Further programs in Staged/bin to put on PATH.
   --  @param On_Path Whether PROGRAM gets /usr/bin/PROGRAM.
   --  @param Package_Name The package's name, PACKAGE; "" for PROGRAM.
   --  @return The configuration, as YAML.

   function Shared_Library_Dependencies (Shlibdeps_Output : String) return Dependency_List;
   --  The Debian dependencies dpkg-shlibdeps -O reports, one per package.
   --  @param Shlibdeps_Output What dpkg-shlibdeps -O printed.
   --  @return Each relation of its shlibs:Depends line, or none.

   function Needed_Libraries (Objdump_Output : String) return Dependency_List;
   --  The libraries an ELF program loads, as an .rpm requires each: by
   --  soname, 64-bit ("libglfw.so.3()(64bit)"), as rpm's own automatic
   --  dependencies name them.
   --  @param Objdump_Output What objdump -p printed for the program.
   --  @return One requirement per NEEDED entry, in order, without repeats.

   type Document_Type is record
      Name         : Unbounded_String;
      Content_Type : Unbounded_String;
      Conforms_To  : Unbounded_String;
      Extension    : Unbounded_String;
      MIME_Type    : Unbounded_String;
   end record;
   --  A kind of file a macOS app opens: its name in Finder ("EPUB book"),
   --  its uniform type identifier ("org.idpf.epub-container"), the type
   --  that one conforms to ("public.zip-archive"), its file extension
   --  ("epub") and MIME type ("application/epub+zip"). The app is listed
   --  for it as a viewer, never as its default (LSHandlerRank Alternate),
   --  and the type is imported, so it is known on a Mac that declares it
   --  nowhere else.

   type Document_Types is array (Positive range <>) of Document_Type;
   No_Documents : constant Document_Types (1 .. 0) := [others => <>];

   function Info_Property_List
     (App             : Application;
      Version         : String;
      Minimum_Version : String;
      Opens           : String := "";
      Documents       : Document_Types := No_Documents)
      return String;
   --  A macOS bundle's Info.plist: the executable, identifier, names,
   --  versions (Leading_Version for the short one), category, the oldest
   --  macOS the program runs on, and its icon (Program.icns in Resources)
   --  when App has a Mac_Icon.
   --  @param App The application.
   --  @param Version The package version.
   --  @param Minimum_Version The oldest macOS ("13.0"), as the binary records it.
   --  @param Opens The program the bundle starts, when not App.Program.
   --  @param Documents The kinds of file the app is offered for in Finder,
   --    which macOS hands it as an open-document event, not an argument.
   --  @return The property list, as XML.

   function With_Library_Path (Manifest : String; Library_Path : String) return String;
   --  A Vulkan driver manifest with its ICD library_path replaced.
   --  @param Manifest The manifest's JSON text.
   --  @param Library_Path The new path, relative to the manifest or absolute.
   --  @return Manifest with that path; Packaging_Error when it names none.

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
      Package_Name   : String := "");
   --  Write PACKAGE-VERSION-linux-x86_64.deb and .rpm to Output_Dir, laid out
   --  as Nfpm_Configuration says. The .deb depends on the packages
   --  dpkg-shlibdeps names for the programs, the .rpm on their libraries by
   --  soname (Needed_Libraries). Needs nfpm, dpkg-shlibdeps and objdump.
   --  @param App The application.
   --  @param Staged The staged tree.
   --  @param Version The package version.
   --  @param Output_Dir Where the packages go; created when missing.
   --  @param Extras Further files to install, such as a desktop entry.
   --  @param Deb_Recommends The .deb's recommendations.
   --  @param Rpm_Recommends The .rpm's recommendations.
   --  @param Other_Programs Further programs in Staged/bin, such as a
   --    windowed one beside a command-line one: linked into /usr/bin too,
   --    and their libraries are depended on as well.
   --  @param On_Path False to leave /usr/bin/PROGRAM out: a name that is not
   --    free there, such as Debian's "editor" alternative, which a package
   --    shipping the path would replace and then remove. The program stays in
   --    /opt/PROGRAM/bin, where a desktop entry can start it.
   --  @param Package_Name The name the packages are installed and removed
   --    by, PACKAGE, when it is not the program's: Debian's "editor" is a
   --    virtual package (nano, vim provide it), which a real package of that
   --    name would answer for. "" keeps PROGRAM. The program and /opt/PROGRAM
   --    keep the program's name.

   procedure Build_Mac_Disk_Image
     (App        : Application;
      Staged     : String;
      Version    : String;
      Output_Dir : String;
      Platform   : String;
      Opens      : String := "";
      Documents  : Document_Types := No_Documents);
   --  Write PROGRAM-VERSION-PLATFORM.dmg to Output_Dir, holding
   --  DISPLAY_NAME.app and a link to /Applications. The app is the programs
   --  of Staged/bin in Contents/MacOS (with any library staged beside them),
   --  the one it starts PROGRAM or Opens; its data in
   --  Contents/share, and every Homebrew library it loads, with Homebrew's
   --  MoltenVK, in Contents/Frameworks, each loaded through
   --  @executable_path/../Frameworks; MoltenVK's driver manifest is in
   --  Contents/Resources/vulkan/icd.d, where the Vulkan loader looks in an
   --  app. So it needs nothing from Homebrew. Everything is signed ad hoc,
   --  which Apple silicon requires and which is all the signing there is
   --  without a Developer ID. The bundled program must start (--version).
   --  @param App The application.
   --  @param Staged The staged tree, the program already stripped.
   --  @param Version The package version.
   --  @param Output_Dir Where the image goes; created when missing.
   --  @param Platform The name's platform part ("macos-arm64").
   --  @param Opens The program the app starts, when not PROGRAM (a windowed
   --    one beside a command-line PROGRAM); PROGRAM must still answer
   --    --version.
   --  @param Documents The kinds of file the app is offered for
   --    (Info_Property_List).

   procedure Build_Windows_Installer
     (Script      : String;
      Staged      : String;
      Version     : String;
      Output_Dir  : String;
      Output_Name : String);
   --  Compile an Inno Setup script into Output_Dir/Output_Name.exe, passing
   --  AppVersion, NumericVersion (Windows_File_Version), SourceDir, OutputDir
   --  and OutputName as preprocessor defines. ISCC is found on PATH or in
   --  Inno Setup 6's default folder.
   --  @param Script The .iss script.
   --  @param Staged The staged tree, installed as it is.
   --  @param Version The package version.
   --  @param Output_Dir Where the setup program goes; created when missing.
   --  @param Output_Name Its name, without .exe.

end Project_Tools.Packaging;
