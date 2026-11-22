with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;

--  Ada source as tokens, for checks that must not be fooled by a comment or
--  a string literal that spells what they look for, nor by how a statement
--  is laid out over lines. One scanner serves both Tokens_Of and
--  Without_Comments, so the two agree on where a comment, a string and a
--  character literal start and end.
package Project_Tools.Ada_Source.Tokens is

   --  A word (identifier, keyword or number), a string or character literal
   --  (its contents, quotes and doubling undone), or a delimiter.
   type Token_Kind is (Word, Literal, Symbol);

   --  One token: its kind; its text, lower case (but a literal's as written,
   --  when tokenized with Preserve_Case); the line it is on; and, for a
   --  literal, whether it is a character literal rather than a string.
   type Token is record
      Kind         : Token_Kind := Symbol;
      Text         : Ada.Strings.Unbounded.Unbounded_String;
      Line         : Positive := 1;
      Is_Character : Boolean := False;
   end record;

   package Token_Vectors is new Ada.Containers.Vectors (Index_Type => Positive, Element_Type => Token);

   --  The tokens of a source, in order.
   subtype Token_List is Token_Vectors.Vector;

   function Is_Symbol (Item : Token; Text : String) return Boolean;
   --  @param Item Token to test.
   --  @param Text Delimiter text, lower case.
   --  @return True when Item is the delimiter Text.

   function Is_Word (Item : Token; Text : String) return Boolean;
   --  @param Item Token to test.
   --  @param Text Word, lower case.
   --  @return True when Item is the word Text.

   function Without_Comments (Text : String; Blank_Strings : Boolean := False) return String;
   --  Text with its Ada comments removed (a "--" outside a string or
   --  character literal, to the end of its line), everything else, line
   --  breaks included, kept where it was. A quote after a word (but one a
   --  character literal may follow, as "when") or after ")" is an attribute's
   --  tick (String'("x")); any other one with a quote two places on opens a
   --  character literal ('-', '"').
   --  @param Text Ada source text.
   --  @param Blank_Strings Replace a string literal's contents with spaces,
   --  its quotes kept, so text in a message neither satisfies nor trips a
   --  search of code.
   --  @return The source without its comments.

   function Tokens_Of (Source : String; Preserve_Case : Boolean := False) return Token_List;
   --  The tokens of an Ada source, comments dropped, words lower-cased.
   --  @param Source Ada source text.
   --  @param Preserve_Case Keep the literals' text as written (words are
   --  lower-cased all the same), for checks of what a literal says.
   --  @return Its tokens, in order.

   function Past_Name_Prefix (Toks : Token_List; From : Positive) return Positive;
   --  Past the prefix of a dotted name starting at From.
   --  @param Toks Tokens to walk.
   --  @param From Index of the name's first word.
   --  @return The index of the last name of A.B.C (that of C); From itself
   --  when no "." follows the word there.

   function Past_Parentheses (Toks : Token_List; From : Positive) return Positive;
   --  Past the parenthesized group opening at From, groups nested in it
   --  included.
   --  @param Toks Tokens to walk.
   --  @param From Index of the opening "(".
   --  @return The index after its closing ")", or past the end.

   function Past_Qualifier (Toks : Token_List; From : Positive) return Positive;
   --  Where a qualification starting at From starts its operand.
   --  @param Toks Tokens to walk.
   --  @param From Index of the qualifying name.
   --  @return Past "string'" or "standard.string'" (any name, dotted, then a
   --  tick) when a "(" follows; From itself otherwise.

   function Past_Openers (Toks : Token_List; From : Positive) return Positive;
   --  Past every "(" and qualification from From on.
   --  @param Toks Tokens to walk.
   --  @param From Index to start at.
   --  @return The index of the first token that is neither.

   function With_Units_Of (Source : String) return String_List;
   --  The units a compilation unit's context clause names in its with
   --  clauses -- limited and private ones too, several to a clause, several
   --  clauses to a line, a clause split over lines anywhere -- in order. The
   --  context clause ends at the first token that is not part of a with
   --  clause, a use clause or a pragma.
   --  @param Source Ada source text of one compilation unit.
   --  @return The dotted unit names, lower case.

   function Separate_Parent_Of (Source : String) return String;
   --  The parent a subunit names in its "separate (Parent)".
   --  @param Source Ada source text of one compilation unit.
   --  @return The parent's dotted name, lower case; "" when Source is no
   --  subunit.

   function Subprograms_With_Parameter
     (Source    : String;
      Mode      : String;
      Type_Name : String) return String_List;
   --  The subprograms Source declares (or defines) that take a parameter of
   --  Type_Name in Mode, however the profile is laid out over lines.
   --  @param Source Ada source text.
   --  @param Mode Parameter mode, lower case, as "in out" or "out".
   --  @param Type_Name Type's simple name, lower case; a parameter whose type
   --  is named in full (Pkg.Type_Name) counts too.
   --  @return The subprograms' simple names, lower case, each once, in order.

end Project_Tools.Ada_Source.Tokens;
