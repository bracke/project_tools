with Ada.Characters.Handling;

package body Project_Tools.Ada_Source.Tokens is

   use Ada.Strings.Unbounded;

   --  What the scanner finds: the spans a source is made of.
   type Span_Kind is (Blank, Comment, Word_Span, String_Span, Character_Span, Symbol_Span);

   function Is_Blank (Char : Character) return Boolean is
     (Char in ' ' | ASCII.LF | ASCII.CR | ASCII.HT | ASCII.VT | ASCII.FF);

   function Is_Word_Character (Char : Character) return Boolean is
     (Char in 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_');

   --  The words after which a character literal may stand ("when 'a'"):
   --  after any other word, as after ")", a quote is an attribute's tick.
   function Precedes_Literal (Name : String) return Boolean is
     (Name = "when" or else Name = "return" or else Name = "in" or else Name = "and" or else Name = "or"
      or else Name = "xor" or else Name = "not" or else Name = "then" or else Name = "else" or else Name = "is"
      or else Name = "of" or else Name = "mod" or else Name = "rem" or else Name = "abs" or else Name = "range"
      or else Name = "do" or else Name = "loop" or else Name = "begin");

   --  The one scanner: every span of Text, in order, blanks and comments
   --  included, so a caller can keep or drop each.
   procedure Scan
     (Text  : String;
      Visit : not null access procedure (Kind : Span_Kind; First, Last : Positive))
   is
      Index       : Positive := Text'First;
      --  The last span that was neither blank nor a comment, for the tick rule.
      Last_Kind   : Span_Kind := Blank;
      Last_Word   : Unbounded_String;
      Last_Symbol : Character := ' ';

      function Ticks_Attribute return Boolean is
        ((Last_Kind = Word_Span
          and then not Precedes_Literal (Ada.Characters.Handling.To_Lower (To_String (Last_Word))))
         or else (Last_Kind = Symbol_Span and then Last_Symbol = ')'));

      procedure Emit (Kind : Span_Kind; First, Last : Positive) is
      begin
         Visit (Kind, First, Last);
         if Kind not in Blank | Comment then
            Last_Kind := Kind;
            if Kind = Word_Span then
               Last_Word := To_Unbounded_String (Text (First .. Last));
            elsif Kind = Symbol_Span then
               Last_Symbol := Text (First);
            end if;
         end if;
         Index := Last + 1;
      end Emit;
   begin
      while Index <= Text'Last loop
         if Is_Blank (Text (Index)) then
            Emit (Blank, Index, Index);
         elsif Text (Index) = '-' and then Index < Text'Last and then Text (Index + 1) = '-' then
            declare
               Last : Positive := Index + 1;
            begin
               while Last < Text'Last and then Text (Last + 1) /= ASCII.LF loop
                  Last := Last + 1;
               end loop;
               Emit (Comment, Index, Last);
            end;
         elsif Text (Index) = '"' then
            --  Up to the closing quote, a doubled one inside it kept; a string
            --  left open ends at its line.
            declare
               Last : Positive := Index;
            begin
               loop
                  exit when Last = Text'Last or else Text (Last + 1) = ASCII.LF;
                  Last := Last + 1;
                  if Text (Last) = '"' then
                     if Last < Text'Last and then Text (Last + 1) = '"' then
                        Last := Last + 1;
                     else
                        exit;
                     end if;
                  end if;
               end loop;
               Emit (String_Span, Index, Last);
            end;
         elsif Text (Index) = '''
           and then Index + 2 <= Text'Last
           and then Text (Index + 2) = '''
           and then not Ticks_Attribute
         then
            Emit (Character_Span, Index, Index + 2);
         elsif Is_Word_Character (Text (Index)) then
            declare
               Last : Positive := Index;
            begin
               while Last < Text'Last and then Is_Word_Character (Text (Last + 1)) loop
                  Last := Last + 1;
               end loop;
               Emit (Word_Span, Index, Last);
            end;
         elsif Index < Text'Last
           and then (Text (Index .. Index + 1) = ":="
                     or else Text (Index .. Index + 1) = "=>"
                     or else Text (Index .. Index + 1) = "..")
         then
            Emit (Symbol_Span, Index, Index + 1);
         else
            Emit (Symbol_Span, Index, Index);
         end if;
      end loop;
   end Scan;

   function Is_Symbol (Item : Token; Text : String) return Boolean is
     (Item.Kind = Symbol and then To_String (Item.Text) = Text);

   function Is_Word (Item : Token; Text : String) return Boolean is
     (Item.Kind = Word and then To_String (Item.Text) = Text);

   function Without_Comments (Text : String; Blank_Strings : Boolean := False) return String is
      Result : String (Text'Range);
      Last   : Natural := Text'First - 1;

      procedure Keep (Kind : Span_Kind; First, Span_Last : Positive) is
      begin
         if Kind = Comment then
            return;
         end if;
         for Index in First .. Span_Last loop
            Last := Last + 1;
            Result (Last) :=
              (if Kind = String_Span and then Blank_Strings and then Text (Index) /= '"' then ' '
               else Text (Index));
         end loop;
      end Keep;
   begin
      Scan (Text, Keep'Access);
      return Result (Text'First .. Last);
   end Without_Comments;

   function Tokens_Of (Source : String; Preserve_Case : Boolean := False) return Token_List is
      Result : Token_List;
      Line   : Positive := 1;

      procedure Add (Kind : Token_Kind; Item : String; Is_Character : Boolean := False) is
      begin
         Result.Append
           (Token'
              (Kind         => Kind,
               Text         =>
                 To_Unbounded_String
                   (if Kind = Literal and then Preserve_Case then Item
                    else Ada.Characters.Handling.To_Lower (Item)),
               Line         => Line,
               Is_Character => Is_Character));
      end Add;

      procedure Take (Kind : Span_Kind; First, Last : Positive) is
      begin
         case Kind is
            when Blank =>
               if Source (First) = ASCII.LF then
                  Line := Line + 1;
               end if;
            when Comment =>
               null;
            when Word_Span =>
               Add (Word, Source (First .. Last));
            when Symbol_Span =>
               Add (Symbol, Source (First .. Last));
            when Character_Span =>
               Add (Literal, Source (First + 1 .. First + 1), Is_Character => True);
            when String_Span =>
               --  The contents, a doubled quote undone; an open string has no
               --  closing quote to drop.
               declare
                  Value : Unbounded_String;
                  Index : Positive := First + 1;
                  Stop  : constant Natural :=
                    (if Last > First and then Source (Last) = '"' then Last - 1 else Last);
               begin
                  while Index <= Stop loop
                     Append (Value, Source (Index));
                     Index := (if Source (Index) = '"' and then Index < Stop then Index + 2 else Index + 1);
                  end loop;
                  Add (Literal, To_String (Value));
               end;
         end case;
      end Take;
   begin
      Scan (Source, Take'Access);
      return Result;
   end Tokens_Of;

   function Past_Name_Prefix (Toks : Token_List; From : Positive) return Positive is
      Next : Positive := From;
   begin
      while Next + 1 <= Toks.Last_Index
        and then Toks (Next).Kind = Word
        and then Is_Symbol (Toks (Next + 1), ".")
      loop
         Next := Next + 2;
      end loop;
      return Next;
   end Past_Name_Prefix;

   function Past_Parentheses (Toks : Token_List; From : Positive) return Positive is
      Next  : Positive := From;
      Depth : Natural := 0;
   begin
      loop
         exit when Next > Toks.Last_Index;
         if Is_Symbol (Toks (Next), "(") then
            Depth := Depth + 1;
         elsif Is_Symbol (Toks (Next), ")") and then Depth > 0 then
            Depth := Depth - 1;
         end if;
         Next := Next + 1;
         exit when Depth = 0;
      end loop;
      return Next;
   end Past_Parentheses;

   function Past_Qualifier (Toks : Token_List; From : Positive) return Positive is
      Next : constant Positive := Past_Name_Prefix (Toks, From);
   begin
      if Next + 2 <= Toks.Last_Index
        and then Toks (Next).Kind = Word
        and then Is_Symbol (Toks (Next + 1), "'")
        and then Is_Symbol (Toks (Next + 2), "(")
      then
         return Next + 2;
      end if;
      return From;
   end Past_Qualifier;

   function Past_Openers (Toks : Token_List; From : Positive) return Positive is
      Next : Positive := From;
   begin
      loop
         if Next <= Toks.Last_Index and then Is_Symbol (Toks (Next), "(") then
            Next := Next + 1;
         elsif Next <= Toks.Last_Index and then Past_Qualifier (Toks, Next) /= Next then
            Next := Past_Qualifier (Toks, Next);
         else
            return Next;
         end if;
      end loop;
   end Past_Openers;

   --  The dotted name starting at From (A.B.C), lower case, and the index
   --  past it.
   procedure Read_Name
     (Toks : Token_List;
      From : Positive;
      Name : out Unbounded_String;
      Next : out Positive)
   is
      Last : constant Positive := Past_Name_Prefix (Toks, From);
   begin
      Name := Null_Unbounded_String;
      Next := From;
      if From > Toks.Last_Index or else Toks (From).Kind /= Word then
         return;
      end if;
      for Index in From .. Last loop
         if Toks (Index).Kind = Word then
            Append (Name, Toks (Index).Text);
         else
            Append (Name, ".");
         end if;
      end loop;
      Next := Last + 1;
   end Read_Name;

   --  Past the ";" that ends the clause holding From.
   function Past_Semicolon (Toks : Token_List; From : Positive) return Positive is
      Next : Positive := From;
   begin
      while Next <= Toks.Last_Index and then not Is_Symbol (Toks (Next), ";") loop
         Next := Next + 1;
      end loop;
      return Next + 1;
   end Past_Semicolon;

   --  Walk Toks's context clause, adding the units its with clauses name to
   --  Units; End_At is where the library item (or "separate") starts.
   procedure Walk_Context
     (Toks   : Token_List;
      Units  : in out Unbounded_String;
      Count  : in out Natural;
      End_At : out Positive)
   is
      Index : Positive := Toks.First_Index;
   begin
      loop
         End_At := Index;
         exit when Index > Toks.Last_Index;
         declare
            Clause : Positive := Index;
         begin
            while Clause <= Toks.Last_Index
              and then (Is_Word (Toks (Clause), "limited") or else Is_Word (Toks (Clause), "private"))
            loop
               Clause := Clause + 1;
            end loop;
            if Clause <= Toks.Last_Index and then Is_Word (Toks (Clause), "with") then
               Clause := Clause + 1;
               loop
                  declare
                     Name : Unbounded_String;
                     Next : Positive;
                  begin
                     Read_Name (Toks, Clause, Name, Next);
                     exit when Name = Null_Unbounded_String;
                     Append (Units, Name & ASCII.LF);
                     Count := Count + 1;
                     Clause := Next;
                     exit when Clause > Toks.Last_Index or else not Is_Symbol (Toks (Clause), ",");
                     Clause := Clause + 1;
                  end;
               end loop;
               Index := Past_Semicolon (Toks, Clause);
            elsif Clause = Index
              and then (Is_Word (Toks (Index), "use") or else Is_Word (Toks (Index), "pragma"))
            then
               Index := Past_Semicolon (Toks, Index);
            else
               exit;
            end if;
         end;
      end loop;
   end Walk_Context;

   --  Lines (each ended by LF) as a list.
   function As_List (Lines : Unbounded_String; Count : Natural) return String_List is
      Result : String_List (1 .. Count);
      Text   : constant String := To_String (Lines);
      Start  : Positive := Text'First;
      Item   : Positive := 1;
   begin
      for Index in Text'Range loop
         if Text (Index) = ASCII.LF then
            Result (Item) := To_Unbounded_String (Text (Start .. Index - 1));
            Item := Item + 1;
            Start := Index + 1;
         end if;
      end loop;
      return Result;
   end As_List;

   function With_Units_Of (Source : String) return String_List is
      Units  : Unbounded_String;
      Count  : Natural := 0;
      End_At : Positive;
   begin
      Walk_Context (Tokens_Of (Source), Units, Count, End_At);
      return As_List (Units, Count);
   end With_Units_Of;

   function Separate_Parent_Of (Source : String) return String is
      Toks   : constant Token_List := Tokens_Of (Source);
      Units  : Unbounded_String;
      Count  : Natural := 0;
      End_At : Positive;
      Name   : Unbounded_String;
      Next   : Positive;
   begin
      Walk_Context (Toks, Units, Count, End_At);
      if End_At + 1 <= Toks.Last_Index
        and then Is_Word (Toks (End_At), "separate")
        and then Is_Symbol (Toks (End_At + 1), "(")
      then
         Read_Name (Toks, End_At + 2, Name, Next);
         if Next <= Toks.Last_Index and then Is_Symbol (Toks (Next), ")") then
            return To_String (Name);
         end if;
      end if;
      return "";
   end Separate_Parent_Of;

   function Subprograms_With_Parameter
     (Source    : String;
      Mode      : String;
      Type_Name : String) return String_List
   is
      Toks  : constant Token_List := Tokens_Of (Source);
      Names : Unbounded_String;
      Count : Natural := 0;

      --  The mode's words: "in out" is two.
      Mode_Toks : constant Token_List := Tokens_Of (Mode);

      function Mode_At (Index : Positive) return Boolean is
        (Index + Natural (Mode_Toks.Length) - 1 <= Toks.Last_Index
         and then (for all Offset in 0 .. Natural (Mode_Toks.Length) - 1 =>
                     Is_Word (Toks (Index + Offset), To_String (Mode_Toks (Mode_Toks.First_Index + Offset).Text))));

      --  Whether the profile in Toks (Open .. Close) has a parameter of Mode
      --  and Type_Name: ": <mode> [pkg.]type_name" ended by ";" or ")".
      function Has_Parameter (Open, Close : Positive) return Boolean is
      begin
         for Index in Open + 1 .. Close - 1 loop
            if Is_Symbol (Toks (Index), ":") and then Mode_At (Index + 1) then
               declare
                  Type_At : constant Positive := Index + 1 + Natural (Mode_Toks.Length);
                  Last    : Positive;
               begin
                  if Type_At < Close and then Toks (Type_At).Kind = Word then
                     Last := Past_Name_Prefix (Toks, Type_At);
                     if Last < Close
                       and then Is_Word (Toks (Last), Type_Name)
                       and then (Is_Symbol (Toks (Last + 1), ";") or else Is_Symbol (Toks (Last + 1), ")"))
                     then
                        return True;
                     end if;
                  end if;
               end;
            end if;
         end loop;
         return False;
      end Has_Parameter;

      function Listed (Name : String) return Boolean is
        (Ada.Strings.Unbounded.Index (ASCII.LF & Names, ASCII.LF & Name & ASCII.LF) > 0);
   begin
      for Index in Toks.First_Index .. Toks.Last_Index - 2 loop
         if (Is_Word (Toks (Index), "procedure") or else Is_Word (Toks (Index), "function"))
           and then Toks (Index + 1).Kind = Word
           and then Is_Symbol (Toks (Index + 2), "(")
         then
            declare
               Name  : constant String := To_String (Toks (Index + 1).Text);
               Close : constant Positive := Past_Parentheses (Toks, Index + 2) - 1;
            begin
               if Close <= Toks.Last_Index and then Has_Parameter (Index + 2, Close) and then not Listed (Name) then
                  Append (Names, Name & ASCII.LF);
                  Count := Count + 1;
               end if;
            end;
         end if;
      end loop;
      return As_List (Names, Count);
   end Subprograms_With_Parameter;

end Project_Tools.Ada_Source.Tokens;
