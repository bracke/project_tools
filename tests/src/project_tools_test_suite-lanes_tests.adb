with Ada.Directories;
with Ada.Strings.Unbounded;

with GNAT.OS_Lib;

with AUnit.Assertions;

with Project_Tools.Files;
with Project_Tools.Lanes;

package body Project_Tools_Test_Suite.Lanes_Tests is
   use AUnit.Assertions;
   use Ada.Strings.Unbounded;
   use type GNAT.OS_Lib.String_Access;
   use type Project_Tools.Lanes.Result_List;

   overriding function Name (Item : Lane_Helper_Test) return AUnit.Message_String is
      pragma Unreferenced (Item);
   begin
      return AUnit.Format ("Lane helpers");
   end Name;

   overriding procedure Run_Test (Item : in out Lane_Helper_Test) is
      pragma Unreferenced (Item);
      Base  : constant String := Project_Tools.Files.Temp_Dir & "/project-tools-lanes-test";
      Tree  : constant String := Base & "/tree";
      Stamp : constant String := Base & "/stamps/lane.stamp";
      Roots : constant Project_Tools.Files.Path_List := [To_Unbounded_String (Tree)];
      True_Path  : GNAT.OS_Lib.String_Access := GNAT.OS_Lib.Locate_Exec_On_Path ("true");
      False_Path : GNAT.OS_Lib.String_Access := GNAT.OS_Lib.Locate_Exec_On_Path ("false");
   begin
      Assert (not Project_Tools.Lanes.Filtered, "a run without --only is not filtered");
      Assert (Project_Tools.Lanes.Selected ("M0-01 anything"), "without --only every lane runs");
      Assert (not Project_Tools.Lanes.Fresh, "a run without --fresh may skip lanes");

      Project_Tools.Files.Delete_Tree (Base);
      Ada.Directories.Create_Path (Tree & "/obj");
      Project_Tools.Files.Write_Text_File (Tree & "/a.adb", "one");
      Project_Tools.Files.Write_Text_File (Tree & "/obj/a.o", "build output");
      declare
         First   : constant String := Project_Tools.Lanes.Fingerprint (Roots, [To_Unbounded_String ("obj")]);
         Skipped : String (First'Range);
         Edited  : String (First'Range);
         Renamed : String (First'Range);
      begin
         Assert (First'Length = 64, "a fingerprint is 64 hexadecimal digits");
         Assert (First = Project_Tools.Lanes.Fingerprint (Roots, [To_Unbounded_String ("obj")]),
                 "the same files give the same fingerprint");
         Project_Tools.Files.Write_Text_File (Tree & "/obj/a.o", "other build output");
         Skipped := Project_Tools.Lanes.Fingerprint (Roots, [To_Unbounded_String ("obj")]);
         Assert (Skipped = First, "a skipped folder does not change the fingerprint");
         Project_Tools.Files.Write_Text_File (Tree & "/a.adb", "two");
         Edited := Project_Tools.Lanes.Fingerprint (Roots, [To_Unbounded_String ("obj")]);
         Assert (Edited /= First, "an edit changes the fingerprint");
         Ada.Directories.Rename (Tree & "/a.adb", Tree & "/b.adb");
         Renamed := Project_Tools.Lanes.Fingerprint (Roots, [To_Unbounded_String ("obj")]);
         Assert (Renamed /= Edited, "a rename changes the fingerprint");
         Assert (Project_Tools.Lanes.Fingerprint ([To_Unbounded_String (Tree & "/b.adb")])
                 /= Project_Tools.Lanes.Fingerprint ([To_Unbounded_String (Tree & "/missing.adb")]),
                 "a single file counts, a missing one adds nothing");

         Assert (not Project_Tools.Lanes.Passed_Before (Stamp, Renamed), "no pass is recorded at first");
         Project_Tools.Lanes.Record_Pass (Stamp, Renamed);
         Assert (Project_Tools.Lanes.Passed_Before (Stamp, Renamed), "a recorded pass is found");
         Assert (not Project_Tools.Lanes.Passed_Before (Stamp, Edited), "other inputs need the lane again");
         Project_Tools.Lanes.Forget_Pass (Stamp);
         Assert (not Project_Tools.Lanes.Passed_Before (Stamp, Renamed), "a forgotten pass is gone");
      end;

      Assert (True_Path /= null and then False_Path /= null, "true and false are on PATH");
      declare
         Results : constant Project_Tools.Lanes.Result_List :=
           Project_Tools.Lanes.Run_Side_By_Side
             ([Project_Tools.Lanes.Job_Of ("passes", True_Path.all, [1 .. 0 => <>]),
               Project_Tools.Lanes.Job_Of ("fails", False_Path.all, [1 .. 0 => <>]),
               Project_Tools.Lanes.Job_Of ("passes again", True_Path.all, [1 .. 0 => <>]),
               Project_Tools.Lanes.Job_Of ("cannot start", Base & "/missing", [1 .. 0 => <>])],
              At_Once => 2);
      begin
         Assert (Results = [True, False, True, False], "each job's own result is returned in order");
      end;
      declare
         Reported : Natural := 0;
         Passes   : Natural := 0;
         procedure Count (Lane : String; Passed : Boolean) is
            pragma Unreferenced (Lane);
         begin
            Reported := Reported + 1;
            Passes := Passes + (if Passed then 1 else 0);
         end Count;
         procedure Run is new Project_Tools.Lanes.Run_Lanes (Count);
         Here  : constant String := Ada.Directories.Current_Directory;
         Lanes : constant Project_Tools.Lanes.Lane_Job_List :=
           [Project_Tools.Lanes.Lane ("passes", True_Path.all, [1 .. 0 => <>], Stamp => Stamp),
            Project_Tools.Lanes.Lane ("fails", False_Path.all, [1 .. 0 => <>], Stamp => Stamp & "2")];
      begin
         Ada.Directories.Create_Path (Base);
         Run (Lanes, Dir => Base, Print => "print");
         Assert (Reported = 2 and then Passes = 1, "both lanes ran and were reported");
         Assert (Ada.Directories.Current_Directory = Here, "the current folder is restored");
         Assert (Project_Tools.Lanes.Passed_Before (Stamp, "print"), "the passing lane's pass is recorded");
         Assert (not Project_Tools.Lanes.Passed_Before (Stamp & "2", "print"), "the failing lane records nothing");
         Reported := 0;
         Run (Lanes, Dir => Base, Print => "print");
         Assert (Reported = 1, "the unchanged passing lane is skipped, the failing one runs again");
         Reported := 0;
         Run (Lanes, Dir => Base, Print => "print", Always_Run => True);
         Assert (Reported = 2, "a run that never skips runs both");
         Reported := 0;
         Run (Lanes, Dir => Base, Print => "other");
         Assert (Reported = 2, "other inputs run both");
      end;
      GNAT.OS_Lib.Free (True_Path);
      GNAT.OS_Lib.Free (False_Path);
      Project_Tools.Files.Delete_Tree (Base);
   end Run_Test;

end Project_Tools_Test_Suite.Lanes_Tests;
