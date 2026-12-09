%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "y.tab.h"

int line_num = 1;

static void count_newlines(const char *text) {
    for (int i = 0; text[i]; i++) {
        if (text[i] == '\n') {
            line_num++;
        }
    }
}
%}

%option noyywrap
%option case-insensitive
%option nounput
%option noinput

DIGIT           [0-9]
LETTER          [A-Za-z]
ID              [A-Za-z0-9]+([_-][A-Za-z0-9]+)*
NUMERIC         [+-]?{DIGIT}+(\.{DIGIT}+)?
CONT_LINE       \r?\n[ ]{6}-[ ]*
ALPHANUMERIC    \'([^\'\r\n]|{CONT_LINE}\')*\'|\"([^\"\r\n]|{CONT_LINE}\")*\"
PIC_PATTERN     PIC(TURE)?([ \t]+IS)?

%%

^[ \t]*\*.*                  { /* Ignora comentários inteiros na coluna 7 */ }
"*>".*                       { /* Ignora comentários inline */ }

{CONT_LINE}                  { count_newlines(yytext); /* Ignora continuação de linha fora de string */ }

"IDENTIFICATION"[ \t]+"DIVISION"    { return T_IDENTIFICATION_DIV; }
"ENVIRONMENT"[ \t]+"DIVISION"       { return T_ENVIRONMENT_DIV; }
"DATA"[ \t]+"DIVISION"              { return T_DATA_DIV; }
"PROCEDURE"[ \t]+"DIVISION"         { return T_PROCEDURE_DIV; }

"PROGRAM-ID"                 { return T_PROGRAM_ID; }
"AUTHOR"                     { return T_AUTHOR; }
"INSTALLATION"               { return T_INSTALLATION; }
"DATE-WRITTEN"               { return T_DATE_WRITTEN; }
"DATE-COMPILED"              { return T_DATE_COMPILED; }
"SECURITY"                   { return T_SECURITY; }
"REMARKS"                    { return T_REMARKS; }

"CONFIGURATION"[ \t]+"SECTION"      { return T_CONFIG_SECTION; }
"INPUT-OUTPUT"[ \t]+"SECTION"       { return T_INPUT_OUTPUT_SECTION; }
"FILE-CONTROL"                      { return T_FILE_CONTROL; }
"OBJECT-COMPUTER"                   { return T_OBJECT_COMPUTER; }
"SOURCE-COMPUTER"                   { return T_SOURCE_COMPUTER; }
"SPECIAL-NAMES"                     { return T_SPECIAL_NAMES; }
"DECIMAL-POINT"                     { return T_DECIMAL_POINT; }

"FILE"[ \t]+"SECTION"               { return T_FILE_SECTION; }
"WORKING-STORAGE"[ \t]+"SECTION"    { return T_WORKING_STORAGE_SECTION; }
"LINKAGE"[ \t]+"SECTION"            { return T_LINKAGE_SECTION; }
"SCREEN"[ \t]+"SECTION"             { return T_SCREEN_SECTION; }

"SELECT"                     { return T_SELECT; }
"ASSIGN"                     { return T_ASSIGN; }
"ORGANIZATION"               { return T_ORGANIZATION; }
"LINE"                       { return T_LINE; }
"SEQUENTIAL"                 { return T_SEQUENTIAL; }
"FD"                         { return T_FD; }

"VALUE"                      { return T_VALUE; }
"SPACES"                     { return T_SPACES; }
"ZEROS"|"ZERO"|"ZEROES"      { return T_ZEROS; }

"DISPLAY"                    { return T_DISPLAY; }
"ACCEPT"                     { return T_ACCEPT; }
"MOVE"                       { return T_MOVE; }
"TO"                         { return T_TO; }
"OPEN"                       { return T_OPEN; }
"CLOSE"                      { return T_CLOSE; }
"INPUT"                      { return T_INPUT; }
"OUTPUT"                     { return T_OUTPUT; }
"READ"                       { return T_READ; }
"WRITE"                      { return T_WRITE; }
"INTO"                       { return T_INTO; }
"AT END"                     { return T_AT_END; }
"NOT AT END"                 { return T_NOT_AT_END; }
"END-READ"                   { return T_END_READ; }

"PERFORM"                    { return T_PERFORM; }
"END-PERFORM"                { return T_END_PERFORM; }
"UNTIL"                      { return T_UNTIL; }
"VARYING"                    { return T_VARYING; }
"FROM"                       { return T_FROM; }
"BY"                         { return T_BY; }
"STOP"                       { return T_STOP; }
"RUN"                        { return T_RUN; }
"EXIT"                       { return T_EXIT; }
"USING"                      { return T_USING; }

"IF"                         { return T_IF; }
"ELSE"                       { return T_ELSE; }
"END-IF"                     { return T_END_IF; }
"EQUAL"|"EQUALS"             { return T_EQUAL; }

"EVALUATE"                   { return T_EVALUATE; }
"WHEN"                       { return T_WHEN; }
"OTHER"                      { return T_OTHER; }
"END-EVALUATE"               { return T_END_EVALUATE; }
"CONTINUE"                   { return T_CONTINUE; }

"INSPECT"                    { return T_INSPECT; }
"TALLYING"                   { return T_TALLYING; }
"FOR"                        { return T_FOR; }
"ALL"                        { return T_ALL; }
"LEADING"                    { return T_LEADING; }

"WITH"                       { return T_WITH; }
"NO"                         { return T_NO; }
"ADVANCING"                  { return T_ADVANCING; }

"OCCURS"                     { return T_OCCURS; }
"TIMES"                      { return T_TIMES; }

"ADD"                        { return T_ADD; }
"SUBTRACT"                   { return T_SUBTRACT; }
"MULTIPLY"                   { return T_MULTIPLY; }
"DIVIDE"                     { return T_DIVIDE; }
"COMPUTE"                    { return T_COMPUTE; }

"SECTION"                    { return T_SECTION; }
"END PROGRAM"                { return T_END_PROGRAM; }
"IS"                         { return T_IS; }
"COMMA"                      { return T_COMMA_KW; }
"AND"                        { return T_AND; }
"OR"                         { return T_OR; }
"NOT"                        { return T_NOT; }

"01"|"02"|"03"|"04"|"05"|"06"|"07"|"08"|"09" |
"10"|"11"|"12"|"15"|"77"|"88"               { yylval.sval = strdup(yytext); return T_LEVEL_NUMBER; }

{PIC_PATTERN}                { return T_PIC; }

[X9A]([0-9]+|\({DIGIT}+\))+(V[90-9]+|\(V{DIGIT}+\))? {
                                yylval.sval = strdup(yytext); 
                                return T_PICTURE_MASK; 
                            }
Z+(\.Z+)*(,Z+)?              { yylval.sval = strdup(yytext); return T_PICTURE_MASK; }

{NUMERIC}                    { yylval.sval = strdup(yytext); return T_NUMERIC_LITERAL; }
{ALPHANUMERIC}               { 
                                count_newlines(yytext);
                                yylval.sval = strdup(yytext); 
                                return T_STRING_LITERAL; 
                            }
{ID}                         { yylval.sval = strdup(yytext); return T_IDENTIFIER; }

"."                          { return T_DOT; }
">="                         { return T_GE_OP; }
"<="                         { return T_LE_OP; }
"<>"                         { return T_NE_OP; }
"="                          { return T_EQUAL_OP; }
">"                          { return T_GREATER_OP; }
"<"                          { return T_LESS_OP; }
"+"                          { return T_PLUS; }
"-"                          { return T_MINUS; }
"*"                          { return T_ASTERISK; }
"/"                          { return T_SLASH; }
"("                          { return T_LPAREN; }
")"                          { return T_RPAREN; }

[ \t\r]+                     { /* Ignora espaços em branco */ }
\n                           { line_num++; }

.                            { yylval.sval = strdup(yytext); return T_IDENTIFIER; }

%%
