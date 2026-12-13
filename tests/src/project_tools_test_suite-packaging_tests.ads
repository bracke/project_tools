with AUnit;
with AUnit.Simple_Test_Cases;

--  The parts of Project_Tools.Packaging that are text in and text out: the
--  builders themselves need the platforms' tools and run in the consuming
--  projects' CI.
package Project_Tools_Test_Suite.Packaging_Tests is

   type Version_Test is new AUnit.Simple_Test_Cases.Test_Case with null record;
   overriding function Name (Item : Version_Test) return AUnit.Message_String;
   overriding procedure Run_Test (Item : in out Version_Test);

   type Linux_Package_Test is new AUnit.Simple_Test_Cases.Test_Case with null record;
   overriding function Name (Item : Linux_Package_Test) return AUnit.Message_String;
   overriding procedure Run_Test (Item : in out Linux_Package_Test);

   type Mac_Bundle_Test is new AUnit.Simple_Test_Cases.Test_Case with null record;
   overriding function Name (Item : Mac_Bundle_Test) return AUnit.Message_String;
   overriding procedure Run_Test (Item : in out Mac_Bundle_Test);

   type Link_Safe_Cleanup_Test is new AUnit.Simple_Test_Cases.Test_Case with null record;
   overriding function Name (Item : Link_Safe_Cleanup_Test) return AUnit.Message_String;
   overriding procedure Run_Test (Item : in out Link_Safe_Cleanup_Test);

end Project_Tools_Test_Suite.Packaging_Tests;
