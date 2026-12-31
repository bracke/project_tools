with Ada.Command_Line;
with Ada.Directories;
with Ada.Text_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

with GNAT.OS_Lib;

with Project_Tools.Files;
with Project_Tools.Processes;

--  Usage: check_generated_artifacts PASS_MESSAGE GENERATE_COMMAND PATH...
--  Pass a fresh directory as the @output argument and compare each generated file.
procedure Check_Generated_Artifacts is
   package P renames Project_Tools.Processes;
   use Ada.Text_IO;
   use type GNAT.OS_Lib.String_Access;

   procedure Put_Line_Diff (Expected : String; Generated : String) is
   --  Emit a small diff-like report of the first differing lines to stderr.
   --  @param Expected Committed artifact contents.
   --  @param Generated Regenerated artifact contents.
      E_Start : Natural := Expected'First;
      G_Start : Natural := Generated'First;

      function Next_LF (Text : String; From : Natural) return Natural is
      begin
         for I in From .. Text'Last loop
            if Text (I) = ASCII.LF then
               return I;
            end if;
         end loop;
         return Text'Last + 1;
      end Next_LF;

      Shown : Natural := 0;
   begin
      while (E_Start <= Expected'Last or else G_Start <= Generated'Last)
        and then Shown < 40
      loop
         declare
            E_End : constant Natural :=
              (if E_Start <= Expected'Last then Next_LF (Expected, E_Start) else E_Start - 1);
            G_End : constant Natural :=
              (if G_Start <= Generated'Last then Next_LF (Generated, G_Start) else G_Start - 1);
            E_Line : constant String :=
              (if E_Start <= Expected'Last then Expected (E_Start .. E_End - 1) else "");
            G_Line : constant String :=
              (if G_Start <= Generated'Last then Generated (G_Start .. G_End - 1) else "");
            Have_E : constant Boolean := E_Start <= Expected'Last;
            Have_G : constant Boolean := G_Start <= Generated'Last;
         begin
            if Have_E /= Have_G or else E_Line /= G_Line then
               if Have_E then
                  Put_Line (Standard_Error, "-" & E_Line);
               end if;
               if Have_G then
                  Put_Line (Standard_Error, "+" & G_Line);
               end if;
               Shown := Shown + 1;
            end if;
            E_Start := (if Have_E then E_End + 1 else E_Start);
            G_Start := (if Have_G then G_End + 1 else G_Start);
         end;
      end loop;
   end Put_Line_Diff;

   function Make_Temp_Directory return String is
   --  @return A freshly created empty temporary directory path.
      FD      : GNAT.OS_Lib.File_Descriptor;
      Name    : GNAT.OS_Lib.String_Access;
      Deleted : Boolean;
   begin
      GNAT.OS_Lib.Create_Temp_File (FD, Name);
      if Name = null then
         raise Program_Error with "could not allocate a temporary output path";
      end if;
      GNAT.OS_Lib.Close (FD);
      GNAT.OS_Lib.Delete_File (Name.all, Deleted);
      declare
         Dir : constant String := Name.all;
      begin
         GNAT.OS_Lib.Free (Name);
         Ada.Directories.Create_Directory (Dir);
         return Dir;
      end;
   end Make_Temp_Directory;

begin
   if Ada.Command_Line.Argument_Count < 3 then
      Put_Line
        (Standard_Error,
         "usage: check_generated_artifacts PASS_MESSAGE GENERATE_COMMAND PATH...");
      Ada.Command_Line.Set_Exit_Status (2);
      return;
   end if;

   declare
      Pass_Message     : constant String := Ada.Command_Line.Argument (1);
      Generate_Command : constant String := Ada.Command_Line.Argument (2);
      --  Keep the original standalone "$1" placeholder for existing callers.
      function Arguments return P.Argument_Vectors.Vector is
         Line : Unbounded_String := To_Unbounded_String (Generate_Command);
         Pos : Natural;
      begin
         loop
            Pos := Index (Line, "$1");
            exit when Pos = 0;
            Replace_Slice (Line, Pos, Pos + 1, "@output");
         end loop;
         return P.Split_Arguments (To_String (Line));
      end Arguments;
      Args : P.Argument_Vectors.Vector := Arguments;
      Program : constant String := P.Locate_Command (To_String (Args.First_Element));
      Temp_Dir : constant String := Make_Temp_Directory;
      Mismatch : Boolean := False;
   begin
      begin
         if Program = "" then
            raise Program_Error with "generator not found: " & To_String (Args.First_Element);
         end if;
         Args.Delete_First;
         for Arg of Args loop
            if Arg = "@output" then
               Arg := To_Unbounded_String (Temp_Dir);
            end if;
         end loop;
         P.Run
           (Label   => "generate artifacts",
            Dir     => Ada.Directories.Current_Directory,
            Program => Program,
            Args    => Args,
            Quiet   => True);

         for Index in 3 .. Ada.Command_Line.Argument_Count loop
            declare
               Path      : constant String := Ada.Command_Line.Argument (Index);
               Generated : constant String := Project_Tools.Files.Join (Temp_Dir, Path);
            begin
               if not Project_Tools.Files.File_Exists (Generated) then
                  Put_Line
                    (Standard_Error,
                     "generated artifact missing: " & Path);
                  Mismatch := True;
               else
                  declare
                     Committed_Text : constant String :=
                       Project_Tools.Files.Read_Raw_File (Path);
                     Generated_Text : constant String :=
                       Project_Tools.Files.Read_Raw_File (Generated);
                  begin
                     if Committed_Text /= Generated_Text then
                        Put_Line
                          (Standard_Error, "generated artifact differs: " & Path);
                        Put_Line_Diff (Committed_Text, Generated_Text);
                        Mismatch := True;
                     end if;
                  end;
               end if;
            end;
         end loop;
      exception
         when others =>
            Project_Tools.Files.Delete_Tree (Temp_Dir);
            raise;
      end;

      Project_Tools.Files.Delete_Tree (Temp_Dir);

      if Mismatch then
         Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
      else
         Put_Line (Pass_Message);
         Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Success);
      end if;
   end;
end Check_Generated_Artifacts;
