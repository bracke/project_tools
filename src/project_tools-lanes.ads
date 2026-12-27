with Ada.Strings.Unbounded;

with Project_Tools.Files;
with Project_Tools.Processes;

--  @summary
--  Helpers that let a gate run fewer lanes.
--  @description
--  A gate can run only the lanes the command line names with --only, skip a lane whose inputs did not
--  change since it last passed (--fresh runs it anyway), and run independent lanes side by side. Which
--  lanes a gate has, and which inputs a lane depends on, stay the caller's.
package Project_Tools.Lanes is

   function Filtered return Boolean;
   --  Whether the command line names lanes with --only, so the run checks part of the gate only.
   --  @return True when --only was given.

   function Selected (Lane : String) return Boolean;
   --  Whether Lane runs: always without --only; otherwise when its label contains one of the words that
   --  follow --only, up to the next argument that starts with "--".
   --  @param Lane The lane's label.
   --  @return True when the lane runs.

   function Fresh return Boolean;
   --  Whether the command line asks for every lane to run even when its inputs did not change.
   --  @return True when --fresh was given.

   function Fingerprint
     (Roots        : Files.Path_List;
      Skip_Entries : Files.Name_List := [1 .. 0 => <>]) return String;
   --  A SHA-256 digest of the path and content of every ordinary file under Roots, in sorted order, so it
   --  changes when a file is added, removed, renamed or edited.
   --  @param Roots The folders whose files the digest covers, or single files; a missing one adds nothing.
   --  @param Skip_Entries Simple names of subfolders left out, such as "obj".
   --  @return The digest as 64 hexadecimal digits.

   function Passed_Before (Stamp : String; Print : String) return Boolean;
   --  Whether the lane recorded in Stamp last passed with inputs of fingerprint Print.
   --  @param Stamp The file recording the lane's last pass.
   --  @param Print The fingerprint of the lane's inputs now.
   --  @return True when Stamp holds Print and --fresh was not given.

   procedure Record_Pass (Stamp : String; Print : String);
   --  Records that the lane passed with inputs of fingerprint Print, creating Stamp's folder if needed.
   --  @param Stamp The file recording the lane's last pass.
   --  @param Print The fingerprint of the lane's inputs.

   procedure Forget_Pass (Stamp : String);
   --  Removes the record of a lane's last pass, after it failed.
   --  @param Stamp The file recording the lane's last pass.

   type Job is record
      Label   : Ada.Strings.Unbounded.Unbounded_String;
      Program : Ada.Strings.Unbounded.Unbounded_String;
      Args    : Processes.Argument_Vectors.Vector;
   end record;
   --  One program for Run_Side_By_Side.
   --  @field Label What the job checks, printed before its output.
   --  @field Program The program to run.
   --  @field Args The program's arguments.

   type Job_List is array (Positive range <>) of Job;
   --  Jobs that do not depend on each other.

   type Result_List is array (Positive range <>) of Boolean;
   --  Whether each job exited with status 0.

   function Job_Of
     (Label   : String;
      Program : String;
      Items   : Processes.Argument_Items) return Job;
   --  A job from plain values.
   --  @param Label What the job checks.
   --  @param Program The program to run.
   --  @param Items The program's arguments.
   --  @return The job.

   function Run_Side_By_Side (Jobs : Job_List; At_Once : Positive := 4) return Result_List;
   --  Runs the jobs in the current folder, at most At_Once at a time, each with its output in a temporary
   --  file, then prints each job's output in the order of Jobs. The caller must have no other child process
   --  running.
   --  @param Jobs The jobs.
   --  @param At_Once The most jobs running at the same time.
   --  @return Whether each job exited with status 0; False when it could not start.

end Project_Tools.Lanes;
