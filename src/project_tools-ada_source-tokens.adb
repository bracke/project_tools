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

end Project_Tools.Ada_Source.Tokens;
