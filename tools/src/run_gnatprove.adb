--  Runs the release GNATprove command for project_tools.gpr from the crate
--  root: alr exec -- gnatprove -P project_tools.gpr --level=0 --mode=check.
--
--  Speed switches on top of that:
--  * -j4 runs four provers at once (gnatprove defaults to one); not -j0:
--    every core at once exhausted memory on a development machine.
--  * --prover=z3,cvc5,altergo: Z3 settles the nonlinear-arithmetic checks
--    CVC5 can spend thousands of steps on, CVC5 follows for the rest, and
--    Alt-Ergo stays last, where its fast failures cost nothing.
--  * --memcached-server=file:<dir> (no server involved) keeps every proved
--    result in obj/gnatprove-cache and reuses it on later runs, so after an
--    edit only the touched checks are proved again. CI saves and restores
--    that folder between runs. gnatprove needs the folder to exist and its
--    path to be absolute, which is why this tool exists instead of a bare
--    command line.

with Ada.Command_Line;
with Ada.Directories;

with GNAT.OS_Lib;
with Project_Tools.Processes;

procedure Run_GNATprove is
   Root   : constant String := Ada.Directories.Current_Directory;
   Cache  : constant String := Root & "/obj/gnatprove-cache";
   Alr    : constant String := Project_Tools.Processes.Locate_Command ("alr");
   Status : Integer;
begin
   Ada.Directories.Create_Path (Cache);
   Status :=
     Project_Tools.Processes.Run_Status
       ("project_tools GNATprove",
        Root,
        Alr,
        GNAT.OS_Lib.Argument_List'
          [new String'("exec"), new String'("--"), new String'("gnatprove"),
           new String'("-P"), new String'("project_tools.gpr"),
           new String'("--level=0"), new String'("--mode=check"),
           new String'("-j4"), new String'("--prover=z3,cvc5,altergo"),
           new String'("--memcached-server=file:" & Cache)]);
   if Status /= 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Run_GNATprove;
