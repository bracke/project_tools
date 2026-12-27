with AUnit;
with AUnit.Simple_Test_Cases;

--  Tests of the gate lane helpers.
package Project_Tools_Test_Suite.Lanes_Tests is

   type Lane_Helper_Test is new AUnit.Simple_Test_Cases.Test_Case with null record;
   overriding function Name (Item : Lane_Helper_Test) return AUnit.Message_String;
   overriding procedure Run_Test (Item : in out Lane_Helper_Test);

end Project_Tools_Test_Suite.Lanes_Tests;
