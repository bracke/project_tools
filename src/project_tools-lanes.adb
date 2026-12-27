with Ada.Command_Line;
with Ada.Containers.Generic_Array_Sort;
with Ada.Directories;
with Ada.Text_IO;

with GNAT.OS_Lib;
with GNAT.SHA256;

package body Project_Tools.Lanes is

   use Ada.Strings.Unbounded;
   use type GNAT.OS_Lib.Process_Id;

   function Starts_With_Dashes (Item : String) return Boolean is
     (Item'Length >= 2 and then Item (Item'First .. Item'First + 1) = "--");

   function Filtered return Boolean is
   begin
      for Index in 1 .. Ada.Command_Line.Argument_Count loop
         if Ada.Command_Line.Argument (Index) = "--only" then
            return True;
         end if;
      end loop;
      return False;
   end Filtered;

   function Selected (Lane : String) return Boolean is
      Within : Boolean := False;
      Named  : Boolean := False;
   begin
      for Index in 1 .. Ada.Command_Line.Argument_Count loop
         declare
            Item : constant String := Ada.Command_Line.Argument (Index);
         begin
            if Item = "--only" then
               Within := True;
               Named := True;
            elsif Starts_With_Dashes (Item) then
               Within := False;
            elsif Within and then Item'Length > 0
              and then Ada.Strings.Unbounded.Index (To_Unbounded_String (Lane), Item) > 0
            then
               return True;
            end if;
         end;
      end loop;
      return not Named;
   end Selected;

   function Fresh return Boolean is
   begin
      for Index in 1 .. Ada.Command_Line.Argument_Count loop
         if Ada.Command_Line.Argument (Index) = "--fresh" then
            return True;
         end if;
      end loop;
      return False;
   end Fresh;

   type Entry_Pair is record
      Key  : Unbounded_String;
      Path : Unbounded_String;
   end record;

   type Entry_List is array (Positive range <>) of Entry_Pair;

   function Before (Left, Right : Entry_Pair) return Boolean is (Left.Key < Right.Key);

   procedure Sort is new Ada.Containers.Generic_Array_Sort (Positive, Entry_Pair, Entry_List, Before);

   function Fingerprint
     (Roots        : Files.Path_List;
      Skip_Entries : Files.Name_List := [1 .. 0 => <>]) return String
   is
      Count : Natural := 0;
   begin
      for Root of Roots loop
         if Files.Directory_Exists (To_String (Root)) then
            Count := Count + Files.List_Tree (To_String (Root), "*", Skip_Entries)'Length;
         elsif Files.File_Exists (To_String (Root)) then
            Count := Count + 1;
         end if;
      end loop;
      declare
         Items   : Entry_List (1 .. Count);
         Last    : Natural := 0;
         Context : GNAT.SHA256.Context := GNAT.SHA256.Initial_Context;
      begin
         for Number in Roots'Range loop
            declare
               Root : constant String := To_String (Roots (Number));
            begin
               if Files.Directory_Exists (Root) then
                  for Path of Files.List_Tree (Root, "*", Skip_Entries) loop
                     Last := Last + 1;
                     Items (Last) :=
                       (Key  => To_Unbounded_String
                                  (Number'Image & ":" & Slice (Path, Root'Length + 1, Length (Path))),
                        Path => Path);
                  end loop;
               elsif Files.File_Exists (Root) then
                  Last := Last + 1;
                  Items (Last) := (Key => To_Unbounded_String (Number'Image & ":"), Path => Roots (Number));
               end if;
            end;
         end loop;
         Sort (Items (1 .. Last));
         for Item of Items (1 .. Last) loop
            declare
               Content : constant String := Files.Read_Raw_File (To_String (Item.Path));
            begin
               GNAT.SHA256.Update (Context, To_String (Item.Key) & ASCII.NUL & Content'Length'Image & ASCII.NUL);
               GNAT.SHA256.Update (Context, Content);
            end;
         end loop;
         return GNAT.SHA256.Digest (Context);
      end;
   end Fingerprint;

   function Passed_Before (Stamp : String; Print : String) return Boolean is
   begin
      if Fresh or else not Files.File_Exists (Stamp) then
         return False;
      end if;
      declare
         Recorded : constant String := Files.Read_Raw_File (Stamp);
      begin
         return Recorded'Length >= Print'Length
           and then Recorded (Recorded'First .. Recorded'First + Print'Length - 1) = Print;
      end;
   end Passed_Before;

   procedure Record_Pass (Stamp : String; Print : String) is
   begin
      Ada.Directories.Create_Path (Ada.Directories.Containing_Directory (Stamp));
      Files.Write_Text_File (Stamp, Print);
   end Record_Pass;

   procedure Forget_Pass (Stamp : String) is
   begin
      Files.Delete_File_If_Present (Stamp);
   end Forget_Pass;

   function Job_Of
     (Label   : String;
      Program : String;
      Items   : Processes.Argument_Items) return Job is
     ((Label => To_Unbounded_String (Label), Program => To_Unbounded_String (Program),
       Args  => Processes.Arguments (Items)));

   function Run_Side_By_Side
     (Jobs          : Job_List;
      At_Once       : Positive := 4;
      Failures_Only : Boolean := False) return Result_List
   is
      Results : Result_List (Jobs'Range) := [others => False];
      Started : array (Jobs'Range) of GNAT.OS_Lib.Process_Id := [others => GNAT.OS_Lib.Invalid_Pid];
      Running : Natural := 0;
      Next    : Positive := Jobs'First;
      Prefix  : constant String :=
        Files.Temp_Dir & "/lane-" & GNAT.OS_Lib.Pid_To_Integer (GNAT.OS_Lib.Current_Process_Id)'Image & "-";

      function Log (Index : Positive) return String is (Prefix & Index'Image & ".log");

      procedure Start (Index : Positive) is
         Args : GNAT.OS_Lib.Argument_List (1 .. Natural (Jobs (Index).Args.Length));
      begin
         for Position in Args'Range loop
            Args (Position) := new String'(To_String (Jobs (Index).Args (Position)));
         end loop;
         Started (Index) :=
           GNAT.OS_Lib.Non_Blocking_Spawn
             (To_String (Jobs (Index).Program), Args, Output_File => Log (Index), Err_To_Out => True);
         for Item of Args loop
            GNAT.OS_Lib.Free (Item);
         end loop;
         if Started (Index) /= GNAT.OS_Lib.Invalid_Pid then
            Running := Running + 1;
         end if;
      end Start;
   begin
      while Next <= Jobs'Last or else Running > 0 loop
         if Next <= Jobs'Last and then Running < At_Once then
            Start (Next);
            Next := Next + 1;
         else
            declare
               Success : Boolean;
               Done    : GNAT.OS_Lib.Process_Id;
            begin
               GNAT.OS_Lib.Wait_Process (Done, Success);
               exit when Done = GNAT.OS_Lib.Invalid_Pid;
               for Index in Jobs'Range loop
                  if Started (Index) = Done then
                     Results (Index) := Success;
                     Running := Running - 1;
                  end if;
               end loop;
            end;
         end if;
      end loop;
      for Index in Jobs'Range loop
         if not (Failures_Only and then Results (Index)) then
            Ada.Text_IO.Put_Line ("--- " & To_String (Jobs (Index).Label));
            if Files.File_Exists (Log (Index)) then
               Ada.Text_IO.Put (Files.Read_Raw_File (Log (Index)));
            end if;
         end if;
         Files.Delete_File_If_Present (Log (Index));
      end loop;
      return Results;
   end Run_Side_By_Side;

   function Unchanged
     (Lane       : String;
      Stamp      : String;
      Print      : String;
      Always_Run : Boolean := False) return Boolean is
   begin
      if Always_Run or else Stamp = "" or else not Passed_Before (Stamp, Print) then
         return False;
      end if;
      Ada.Text_IO.Put_Line ("PASS    " & Lane & " (unchanged since it passed; --fresh runs it)");
      return True;
   end Unchanged;

   procedure Remember
     (Stamp      : String;
      Print      : String;
      Passed     : Boolean;
      Always_Run : Boolean := False) is
   begin
      if Stamp = "" or else Always_Run then
         return;
      elsif Passed then
         Record_Pass (Stamp, Print);
      else
         Forget_Pass (Stamp);
      end if;
   end Remember;

   function Lane
     (Label   : String;
      Program : String;
      Items   : Processes.Argument_Items;
      Stamp   : String := "") return Lane_Job is
     ((Work => Job_Of (Label, Program, Items), Stamp => To_Unbounded_String (Stamp)));

   procedure Run_Lanes
     (Items      : Lane_Job_List;
      Dir        : String;
      Print      : String := "";
      Always_Run : Boolean := False;
      At_Once    : Positive := 4)
   is
      Chosen : Job_List (1 .. Items'Length);
      Origin : array (1 .. Items'Length) of Positive := [others => 1];
      Count  : Natural := 0;
   begin
      for Number in Items'Range loop
         declare
            Label : constant String := To_String (Items (Number).Work.Label);
         begin
            if Selected (Label) and then not Unchanged (Label, To_String (Items (Number).Stamp), Print, Always_Run)
            then
               Count := Count + 1;
               Chosen (Count) := Items (Number).Work;
               Origin (Count) := Number;
            end if;
         end;
      end loop;
      if Count = 0 then
         return;
      end if;
      declare
         Previous : constant String := Ada.Directories.Current_Directory;
      begin
         Ada.Directories.Set_Directory (Dir);
         declare
            Results : constant Result_List := Run_Side_By_Side (Chosen (1 .. Count), At_Once);
         begin
            Ada.Directories.Set_Directory (Previous);
            for Number in 1 .. Count loop
               Report (To_String (Chosen (Number).Label), Results (Number));
               Remember (To_String (Items (Origin (Number)).Stamp), Print, Results (Number), Always_Run);
            end loop;
         end;
      end;
   end Run_Lanes;

end Project_Tools.Lanes;
