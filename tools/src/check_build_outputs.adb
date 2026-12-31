with Ada.Command_Line;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with Project_Tools.Links;
with Project_Tools.Processes;

procedure Check_Build_Outputs is
   use Ada.Command_Line;
   use Ada.Directories;
   use Ada.Text_IO;
   use Project_Tools.Processes;

   function Ends (S, Tail : String) return Boolean is
     (S'Length >= Tail'Length and then S (S'Last - Tail'Length + 1 .. S'Last) = Tail);

   function Native_Binary (Path : String) return Boolean is
      use Ada.Streams;
      package IO renames Ada.Streams.Stream_IO;
      File : IO.File_Type;
      Data : Stream_Element_Array (1 .. 4);
      Last : Stream_Element_Offset;
   begin
      IO.Open (File, IO.In_File, Path);
      IO.Read (File, Data, Last);
      IO.Close (File);
      return Last = 4 and then
        (Data = [127, 69, 76, 70] or else Data = [207, 250, 237, 254]
         or else Data = [254, 237, 250, 207] or else Data (1 .. 2) = [77, 90]);
   end Native_Binary;

   procedure Inspect (Path : String) is
      Name : constant String := Simple_Name (Path);
   begin
      if Project_Tools.Links.Is_Link (Path) or else not Exists (Path) or else Kind (Path) /= Ordinary_File then
         return;
      end if;
      if Extension (Name) in "ali" | "o" | "a" | "so" | "exe" | "dylib" | "dll" | "bexch" | "lexch"
        | "gcno" | "gcda" | "gcov"
        or else Ends (Name, ".gcov.json.gz")
        or else (Name'Length > 14 and then Name (1 .. 10) = "GNAT-TEMP-" and then Ends (Name, ".TMP"))
        or else Ends (Name, ".adb.stdout") or else Ends (Name, ".adb.stderr")
        or else Ends (Name, ".ads.stdout") or else Ends (Name, ".ads.stderr")
        or else (Name'Length > 3 and then Name (1 .. 3) = "b__" and then Extension (Name) in "adb" | "ads")
        or else (Extension (Name) = "" and then Native_Binary (Path))
      then
         Put_Line (Standard_Error, "unexpected build output: " & Path);
         Set_Exit_Status (Failure);
      end if;
   end Inspect;

   procedure Visit (Item : Directory_Entry_Type) is
   begin
      Inspect (Full_Name (Item));
   end Visit;

   procedure Check_Index (Root : String) is
      Result : constant Captured_Process := Capture
        ("list tracked files", Root, Locate_Command ("git"),
         Arguments ([Argument ("ls-files"), Argument ("-z")]));
      Paths : constant String := Ada.Strings.Unbounded.To_String (Result.Output);
      Start : Positive := Paths'First;
   begin
      if Result.Status /= 0 then
         raise Program_Error with "git ls-files failed in " & Root;
      end if;
      for I in Paths'Range loop
         if Paths (I) = ASCII.NUL then
            declare
               Relative : constant String := Paths (Start .. I - 1);
               Path : constant String := Root & "/" & Relative;
            begin
               --  Inspect ignored files beside nested manifests as well. In
               --  particular, tests/ is often an independent Alire crate.
               if Ends (Relative, "/alire.toml") and then Exists (Path)
                 and then not Project_Tools.Links.Is_Link (Containing_Directory (Path))
               then
                  Search (Containing_Directory (Path), "", [Ordinary_File => True, others => False], Visit'Access);
               elsif (for some C of Relative => C = '/') then
                  Inspect (Path);
               end if;
            end;
            Start := I + 1;
         end if;
      end loop;
   end Check_Index;

   Tracked : constant Boolean := Argument_Count > 0 and then Argument (1) = "--tracked";
   First   : constant Positive := (if Tracked then 2 else 1);
begin
   if Argument_Count < First then
      Put_Line (Standard_Error, "usage: check_build_outputs [--tracked] DIRECTORY ...");
      Set_Exit_Status (Failure);
   end if;
   for I in First .. Argument_Count loop
      Search (Argument (I), "", [Ordinary_File => True, others => False], Visit'Access);
      if Tracked then
         Check_Index (Argument (I));
      end if;
   end loop;
end Check_Build_Outputs;
