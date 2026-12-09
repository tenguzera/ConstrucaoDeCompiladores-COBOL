%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include "symtab.h"

extern int yylex(void);
extern int line_num;
extern char* yytext;
void yyerror(const char *s);

typedef struct {
    int label_id;
} IfStackFrame;

static IfStackFrame if_stack[256];
static int if_stack_top = 0;
static int label_counter = 0;
static int filler_counter = 0;

static char *first_procedure_name = NULL;
static char *current_fd_file = NULL;

static char *current_pic = NULL;
static char *current_value = NULL;
static int current_occurs = 0;

/* Controle de OCCURS herdado por subníveis de grupo */
static int group_occurs_level = 0;
static int group_occurs_count = 0;

/* Controle de EVALUATE ... WHEN */
static char *eval_stack[64];
static int eval_branch_count[64];
static int eval_top = 0;

static void push_if_frame(int label_id) {
    if (if_stack_top < 256) {
        if_stack[if_stack_top++].label_id = label_id;
    }
}

static IfStackFrame pop_if_frame(void) {
    if (if_stack_top > 0) {
        return if_stack[--if_stack_top];
    }
    IfStackFrame dummy = {-1};
    return dummy;
}

static int digits_only(const char *s) {
    if (!s || !*s) return 0;
    if (*s == '+' || *s == '-') s++;
    int count = 0;
    while (*s) {
        if (!isdigit((unsigned char)*s) && *s != '.') return 0;
        if (isdigit((unsigned char)*s)) count++;
        s++;
    }
    return count > 0;
}

static char* sanitize_identifier(const char *id) {
    if (!id) return NULL;

    if (strcasecmp(id, "FILLER") == 0) {
        char *clean = malloc(32);
        sprintf(clean, "filler_%d", ++filler_counter);
        return clean;
    }

    if (digits_only(id) || id[0] == '\'' || id[0] == '"') {
        return strdup(id);
    }

    char *clean = malloc(strlen(id) + 64);
    int pos = 0;

    if (isdigit((unsigned char)id[0])) {
        pos += sprintf(clean, "p_");
    }

    for (int i = 0; id[i]; i++) {
        if (id[i] == '-') {
            clean[pos++] = '_';
        } else {
            clean[pos++] = id[i];
        }
    }
    clean[pos] = '\0';
    return clean;
}

static char* format_literal(const char *val) {
    if (!val) return strdup("\"\"");
    if (val[0] == '\'' || val[0] == '"') {
        char quote = val[0];
        int len = strlen(val);
        char *formatted = malloc(len * 2 + 3);
        int pos = 0;
        formatted[pos++] = '"';
        for (int i = 1; i < len - 1; i++) {
            if (val[i] == '\r' || val[i] == '\n') {
                while (i + 1 < len - 1 && val[i + 1] != quote) {
                    i++;
                }
                if (i + 1 < len - 1 && val[i + 1] == quote) {
                    i++;
                }
                continue;
            }
            if (val[i] == '"') {
                formatted[pos++] = '\\';
            }
            formatted[pos++] = val[i];
        }
        formatted[pos++] = '"';
        formatted[pos] = '\0';
        return formatted;
    }
    return strdup(val);
}

static void parse_pic_clause(const char *mask, DataType *type, int *size, int *decimals) {
    if (!mask) return;
    int len = strlen(mask);
    *size = 0;
    *decimals = 0;

    if (mask[0] == '9') {
        *type = TYPE_NUMERIC;
    } else if (mask[0] == 'X' || mask[0] == 'x') {
        *type = TYPE_ALPHANUMERIC;
    } else {
        *type = TYPE_EDITED;
    }

    const char *p = mask;
    int in_decimal = 0;
    while (*p) {
        if (*p == 'V' || *p == 'v') {
            in_decimal = 1;
            p++;
            continue;
        }
        if (*p == '9' || *p == 'X' || *p == 'x' || *p == 'A' || *p == 'a' || *p == 'Z' || *p == 'z') {
            if (*(p + 1) == '(') {
                int val = atoi(p + 2);
                *size += val;
                if (in_decimal) *decimals += val;
                const char *close = strchr(p + 2, ')');
                if (close) p = close + 1;
                else break;
            } else {
                *size += 1;
                if (in_decimal) *decimals += 1;
                p++;
            }
        } else {
            p++;
        }
    }

    if (*size == 0) {
        *size = len;
    }
}

/* Gera código C para preencher os campos do registro a partir de _line_buf com base nos tamanhos PIC */
static void emit_read_fields(const char *file_name, const char *into_record) {
    Symbol *fields[128];
    int count = symtab_get_file_fields(file_name, fields, 128);
    if (count == 0 && into_record) {
        count = symtab_get_record_fields(into_record, fields, 128);
    }

    printf("            _line_buf[strcspn(_line_buf, \"\\r\\n\")] = '\\0';\n");
    printf("            int _line_len = (int)strlen(_line_buf);\n");

    int offset = 0;
    for (int i = 0; i < count; i++) {
        Symbol *f = fields[i];
        int sz = f->size > 0 ? f->size : 1;
        printf("            {\n");
        printf("                char _fld_buf[%d];\n", sz + 1);
        printf("                if (_line_len > %d) {\n", offset);
        printf("                    int _avail = _line_len - %d;\n", offset);
        printf("                    int _to_copy = _avail < %d ? _avail : %d;\n", sz, sz);
        printf("                    memcpy(_fld_buf, _line_buf + %d, _to_copy);\n", offset);
        printf("                    _fld_buf[_to_copy] = '\\0';\n");
        printf("                } else {\n");
        printf("                    _fld_buf[0] = '\\0';\n");
        printf("                }\n");

        if (f->type == TYPE_NUMERIC) {
            if (f->decimal_places > 0) {
                double divisor = 1.0;
                for (int d = 0; d < f->decimal_places; d++) divisor *= 10.0;
                printf("                %s = strtod(_fld_buf, NULL) / %g;\n", f->name, divisor);
            } else {
                printf("                %s = strtod(_fld_buf, NULL);\n", f->name);
            }
        } else {
            printf("                strncpy(%s, _fld_buf, sizeof(%s) - 1);\n", f->name, f->name);
            printf("                %s[sizeof(%s) - 1] = '\\0';\n", f->name, f->name);
        }
        printf("            }\n");
        offset += sz;
    }
}

static int in_function = 0;
%}

%union {
    char *sval;
    int ival;
}

/* Tokens */
%token T_IDENTIFICATION_DIV T_ENVIRONMENT_DIV T_DATA_DIV T_PROCEDURE_DIV
%token T_PROGRAM_ID T_AUTHOR T_INSTALLATION T_DATE_WRITTEN T_DATE_COMPILED T_SECURITY T_REMARKS
%token T_CONFIG_SECTION T_INPUT_OUTPUT_SECTION T_FILE_CONTROL T_OBJECT_COMPUTER T_SOURCE_COMPUTER
%token T_SPECIAL_NAMES T_DECIMAL_POINT
%token T_FILE_SECTION T_WORKING_STORAGE_SECTION T_LINKAGE_SECTION T_SCREEN_SECTION
%token T_SELECT T_ASSIGN T_ORGANIZATION T_LINE T_SEQUENTIAL T_FD
%token <sval> T_LEVEL_NUMBER T_PICTURE_MASK
%token T_PIC T_VALUE T_SPACES T_ZEROS
%token T_OCCURS T_TIMES T_WITH T_NO T_ADVANCING
%token T_EVALUATE T_WHEN T_OTHER T_END_EVALUATE T_CONTINUE T_INSPECT T_TALLYING T_FOR T_ALL T_LEADING

%token T_DISPLAY T_ACCEPT T_MOVE T_TO T_OPEN T_CLOSE T_INPUT T_OUTPUT
%token T_READ T_WRITE T_INTO T_AT_END T_NOT_AT_END T_END_READ
%token T_PERFORM T_END_PERFORM T_UNTIL T_STOP T_RUN T_EXIT T_USING T_VARYING T_FROM T_BY
%token T_IF T_ELSE T_END_IF T_EQUAL
%token T_ADD T_SUBTRACT T_MULTIPLY T_DIVIDE T_COMPUTE
%token T_SECTION T_END_PROGRAM T_IS T_COMMA_KW T_AND T_OR T_NOT
%token <sval> T_IDENTIFIER T_NUMERIC_LITERAL T_STRING_LITERAL
%token T_DOT T_EQUAL_OP T_GREATER_OP T_LESS_OP T_GE_OP T_LE_OP T_NE_OP
%token T_PLUS T_MINUS T_ASTERISK T_SLASH T_LPAREN T_RPAREN

%type <sval> literal_value val_operand display_item expr term factor condition rel_op target_operand numeric_value
%type <ival> open_mode

%nonassoc LOWER_THAN_ELSE
%nonassoc T_ELSE
%left T_OR
%left T_AND
%nonassoc T_EQUAL T_EQUAL_OP T_GREATER_OP T_LESS_OP T_GE_OP T_LE_OP T_NE_OP

%start program

%%

program:
    {
        printf("/* Código C Gerado a partir do COBOL */\n");
        printf("#pragma GCC diagnostic ignored \"-Wimplicit-function-declaration\"\n");
        printf("#include <stdio.h>\n");
        printf("#include <stdlib.h>\n");
        printf("#include <string.h>\n\n");
    }
    identification_division
    environment_division_opt
    data_division_opt
    procedure_division
    end_program_opt
    {
        if (in_function) {
            printf("}\n\n");
        }
        printf("int main(void) {\n");
        if (first_procedure_name) {
            printf("    %s();\n", first_procedure_name);
            free(first_procedure_name);
            first_procedure_name = NULL;
        }
        printf("    return 0;\n");
        printf("}\n");
    }
    ;

end_program_opt:
    /* vazio */
    | T_END_PROGRAM T_IDENTIFIER T_DOT
    ;

/* --- 1. IDENTIFICATION DIVISION --- */
identification_division:
    T_IDENTIFICATION_DIV T_DOT program_id_clause optional_header_clauses
    ;

program_id_clause:
    T_PROGRAM_ID T_DOT T_IDENTIFIER T_DOT
    ;

optional_header_clauses:
    /* vazio */
    | optional_header_clauses header_clause
    ;

header_clause:
    T_AUTHOR T_DOT text_until_dot T_DOT
    | T_INSTALLATION T_DOT text_until_dot T_DOT
    | T_DATE_WRITTEN T_DOT text_until_dot T_DOT
    | T_DATE_COMPILED T_DOT text_until_dot T_DOT
    | T_SECURITY T_DOT text_until_dot T_DOT
    | T_REMARKS T_DOT text_until_dot T_DOT
    ;

text_until_dot:
    text_item
    | text_until_dot text_item
    ;

text_item:
    T_IDENTIFIER | T_STRING_LITERAL | numeric_value | T_LPAREN | T_RPAREN | T_MINUS | T_PLUS | T_EQUAL_OP | T_SLASH | T_ASTERISK
    ;

/* --- 2. ENVIRONMENT DIVISION --- */
environment_division_opt:
    /* vazio */
    | T_ENVIRONMENT_DIV T_DOT env_section_list
    ;

env_section_list:
    /* vazio */
    | env_section_list config_section
    | env_section_list input_output_section
    ;

config_section:
    T_CONFIG_SECTION T_DOT config_clauses
    ;

config_clauses:
    /* vazio */
    | config_clauses T_SPECIAL_NAMES T_DOT T_DECIMAL_POINT T_IS T_COMMA_KW T_DOT
    | config_clauses T_SOURCE_COMPUTER T_DOT text_until_dot T_DOT
    | config_clauses T_OBJECT_COMPUTER T_DOT text_until_dot T_DOT
    ;

input_output_section:
    T_INPUT_OUTPUT_SECTION T_DOT file_control_clause_opt
    ;

file_control_clause_opt:
    /* vazio */
    | T_FILE_CONTROL T_DOT select_statements
    ;

select_statements:
    /* vazio */
    | select_statements select_statement
    ;

select_statement:
    T_SELECT T_IDENTIFIER T_ASSIGN T_TO T_STRING_LITERAL select_options_opt T_DOT
    {
        char *clean_name = sanitize_identifier($2);
        char *fmt_file = format_literal($5);
        symtab_insert_file(clean_name, fmt_file);
        printf("FILE *file_%s = NULL;\n", clean_name);
        free(clean_name);
        free(fmt_file);
    }
    ;

select_options_opt:
    /* vazio */
    | T_ORGANIZATION T_IS T_LINE T_SEQUENTIAL
    | T_ORGANIZATION T_LINE T_SEQUENTIAL
    ;

/* --- 3. DATA DIVISION --- */
data_division_opt:
    /* vazio */
    | T_DATA_DIV T_DOT data_section_list
    ;

data_section_list:
    /* vazio */
    | data_section_list file_section
    | data_section_list working_storage_section
    | data_section_list linkage_section
    ;

file_section:
    T_FILE_SECTION T_DOT fd_entries
    {
        if (current_fd_file) {
            free(current_fd_file);
            current_fd_file = NULL;
        }
    }
    ;

fd_entries:
    /* vazio */
    | fd_entries fd_entry
    ;

fd_entry:
    T_FD T_IDENTIFIER T_DOT
    {
        if (current_fd_file) free(current_fd_file);
        current_fd_file = sanitize_identifier($2);
    }
    data_item_list
    ;

working_storage_section:
    T_WORKING_STORAGE_SECTION T_DOT
    {
        if (current_fd_file) {
            free(current_fd_file);
            current_fd_file = NULL;
        }
    }
    data_item_list
    ;

linkage_section:
    T_LINKAGE_SECTION T_DOT
    {
        if (current_fd_file) {
            free(current_fd_file);
            current_fd_file = NULL;
        }
    }
    data_item_list
    ;

data_item_list:
    /* vazio */
    | data_item_list data_item
    ;

data_item:
    T_LEVEL_NUMBER T_IDENTIFIER {
        current_pic = NULL;
        current_value = NULL;
        current_occurs = 0;
    } clause_list T_DOT
    {
        char *clean_name = sanitize_identifier($2);
        int lvl = atoi($1);
        DataType type = TYPE_ALPHANUMERIC;
        int sz = 1;
        int dec = 0;

        /* Reseta OCCURS de grupo se saímos do nível do grupo */
        if (group_occurs_level > 0 && lvl <= group_occurs_level) {
            group_occurs_level = 0;
            group_occurs_count = 0;
        }

        int effective_occurs = current_occurs > 0 ? current_occurs : group_occurs_count;

        if (current_pic) {
            parse_pic_clause(current_pic, &type, &sz, &dec);
            symtab_insert_var(clean_name, lvl, type, sz, dec, current_value, current_fd_file, 0);

            if (effective_occurs > 0) {
                if (type == TYPE_NUMERIC) {
                    printf("double %s[%d] = {0};\n", clean_name, effective_occurs + 1);
                } else {
                    printf("char %s[%d][%d] = {{0}};\n", clean_name, effective_occurs + 1, sz + 1);
                }
            } else {
                if (type == TYPE_NUMERIC) {
                    double init_val = current_value ? atof(current_value) : 0.0;
                    printf("double %s = %g;\n", clean_name, init_val);
                } else {
                    char *init_str = current_value ? format_literal(current_value) : strdup("\"\"");
                    printf("char %s[%d] = %s;\n", clean_name, sz + 1, init_str);
                    free(init_str);
                }
            }
        } else {
            /* Item de Grupo / Subnível */
            if (!symtab_lookup_var(clean_name)) {
                symtab_insert_var(clean_name, lvl, TYPE_ALPHANUMERIC, 0, 0, NULL, current_fd_file, 1);
            }
            if (current_occurs > 0) {
                group_occurs_level = lvl;
                group_occurs_count = current_occurs;
                printf("/* Grupo %s com OCCURS %d */\n", clean_name, current_occurs);
            }
        }
        free(clean_name);
    }
    ;

clause_list:
    /* vazio */
    | clause_list single_clause
    ;

single_clause:
    T_PIC T_PICTURE_MASK { current_pic = $2; }
    | T_PIC T_IDENTIFIER { current_pic = $2; }
    | T_VALUE literal_value { current_value = $2; }
    | T_OCCURS numeric_value T_TIMES { current_occurs = atoi($2); }
    ;

numeric_value:
    T_NUMERIC_LITERAL { $$ = $1; }
    | T_LEVEL_NUMBER  { $$ = $1; }
    ;

literal_value:
    T_STRING_LITERAL    { $$ = $1; }
    | numeric_value     { $$ = $1; }
    | T_ZEROS           { $$ = "0"; }
    | T_SPACES          { $$ = "\" \""; }
    ;

/* --- 4. PROCEDURE DIVISION --- */
procedure_division:
    T_PROCEDURE_DIV T_DOT procedure_blocks
    | T_PROCEDURE_DIV T_USING procedure_using_list T_DOT procedure_blocks
    ;

procedure_using_list:
    T_IDENTIFIER
    | procedure_using_list T_IDENTIFIER
    | procedure_using_list T_COMMA_KW T_IDENTIFIER
    ;

procedure_blocks:
    /* vazio */
    | procedure_blocks section_header
    | procedure_blocks paragraph_header
    | procedure_blocks sentence
    ;

section_header:
    T_IDENTIFIER T_SECTION T_DOT
    {
        char *clean_name = sanitize_identifier($1);
        symtab_insert_label(clean_name);
        if (!first_procedure_name) {
            first_procedure_name = strdup(clean_name);
        }
        if (in_function) {
            printf("}\n\n");
        }
        printf("void %s(void) {\n", clean_name);
        in_function = 1;
        free(clean_name);
    }
    ;

paragraph_header:
    T_IDENTIFIER T_DOT
    {
        char *clean_name = sanitize_identifier($1);
        symtab_insert_label(clean_name);
        if (!first_procedure_name) {
            first_procedure_name = strdup(clean_name);
        }
        if (in_function) {
            printf("}\n\n");
        }
        printf("void %s(void) {\n", clean_name);
        in_function = 1;
        free(clean_name);
    }
    ;

sentence:
    statement_list T_DOT
    ;

statement_list:
    statement
    | statement_list statement
    ;

statement:
    display_stmt
    | accept_stmt
    | move_stmt
    | open_stmt
    | close_stmt
    | read_stmt
    | write_stmt
    | perform_stmt
    | stop_stmt
    | exit_stmt
    | if_stmt
    | add_stmt
    | compute_stmt
    | evaluate_stmt
    | continue_stmt
    | end_program_stmt
    ;

end_program_stmt:
    T_END_PROGRAM T_IDENTIFIER
    ;

continue_stmt:
    T_CONTINUE
    ;

evaluate_stmt:
    T_EVALUATE val_operand
    {
        char *clean_val = sanitize_identifier($2);
        eval_stack[eval_top] = clean_val;
        eval_branch_count[eval_top] = 0;
        eval_top++;
    }
    evaluate_when_list evaluate_end_opt
    {
        eval_top--;
        if (eval_branch_count[eval_top] > 0) {
            printf("    }\n");
        }
        free(eval_stack[eval_top]);
    }
    ;

evaluate_when_list:
    evaluate_when_clause
    | evaluate_when_list evaluate_when_clause
    ;

evaluate_when_clause:
    T_WHEN val_operand
    {
        int idx = eval_top - 1;
        char *target = eval_stack[idx];
        char *clean_when = sanitize_identifier($2);
        char base_target[128];
        sscanf(target, "%127[^\\[]", base_target);
        Symbol *sym = symtab_lookup_var(base_target);
        char *fmt_when = format_literal($2);

        if (eval_branch_count[idx] == 0) {
            printf("    if (");
        } else {
            printf("    } else if (");
        }

        if (sym && sym->type == TYPE_NUMERIC) {
            printf("%s == %s) {\n", target, clean_when);
        } else {
            printf("strcmp(%s, %s) == 0) {\n", target, fmt_when);
        }
        eval_branch_count[idx]++;
        free(clean_when);
        free(fmt_when);
    }
    statement_list
    | T_WHEN T_OTHER
    {
        int idx = eval_top - 1;
        if (eval_branch_count[idx] > 0) {
            printf("    } else {\n");
        } else {
            printf("    {\n");
        }
        eval_branch_count[idx]++;
    }
    statement_list
    ;

evaluate_end_opt:
    /* vazio */
    | T_END_EVALUATE
    ;

display_stmt:
    T_DISPLAY display_item_list display_advancing_opt
    {
        printf("    printf(\"\\n\");\n");
    }
    ;

display_advancing_opt:
    /* vazio */
    | T_WITH T_NO T_ADVANCING
    ;

display_item_list:
    display_item
    | display_item_list display_item
    ;

display_item:
    val_operand
    {
        char *clean_val = sanitize_identifier($1);
        char base_var[128];
        sscanf(clean_val, "%127[^\\[]", base_var);
        Symbol *sym = symtab_lookup_var(base_var);
        char *fmt_val = format_literal($1);

        if (sym) {
            if (sym->type == TYPE_NUMERIC) {
                if (sym->decimal_places == 0 && sym->size > 1) {
                    printf("    printf(\"%%0%d.0f \", %s);\n", sym->size, clean_val);
                } else {
                    printf("    printf(\"%%g \", %s);\n", clean_val);
                }
            } else {
                printf("    printf(\"%%s \", %s);\n", clean_val);
            }
        } else {
            printf("    printf(\"%%s \", %s);\n", fmt_val);
        }
        $$ = $1;
        free(clean_val);
        free(fmt_val);
    }
    ;

accept_stmt:
    T_ACCEPT target_operand
    {
        char *clean_name = sanitize_identifier($2);
        char base_var[128];
        sscanf(clean_name, "%127[^\\[]", base_var);
        Symbol *sym = symtab_lookup_var(base_var);
        if (!sym) {
            fprintf(stderr, "Erro Semântico: Variável do ACCEPT '%s' não declarada.\n", $2);
        } else {
            if (sym->type == TYPE_NUMERIC) {
                printf("    scanf(\"%%lf\", &%s);\n", clean_name);
            } else {
                printf("    scanf(\"%%s\", %s);\n", clean_name);
            }
        }
        free(clean_name);
    }
    ;

move_stmt:
    T_MOVE val_operand T_TO target_operand
    {
        char *clean_dest = sanitize_identifier($4);
        char *clean_src = sanitize_identifier($2);
        char base_dest[128], base_src[128];
        sscanf(clean_dest, "%127[^\\[]", base_dest);
        sscanf(clean_src, "%127[^\\[]", base_src);

        Symbol *dest = symtab_lookup_var(base_dest);
        Symbol *src = symtab_lookup_var(base_src);
        char *fmt_src = format_literal($2);

        if (dest) {
            if (dest->type == TYPE_NUMERIC) {
                if (digits_only(clean_src) || (src && src->type == TYPE_NUMERIC)) {
                    printf("    %s = %s;\n", clean_dest, clean_src);
                } else {
                    printf("    %s = atof(%s);\n", clean_dest, fmt_src);
                }
            } else {
                if (src && src->type == TYPE_NUMERIC) {
                    printf("    snprintf(%s, sizeof(%s), \"%%g\", %s);\n", clean_dest, clean_dest, clean_src);
                } else {
                    const char *val_to_copy = (src || digits_only(clean_src) || strchr(clean_src, '[')) ? clean_src : fmt_src;
                    printf("    strncpy(%s, %s, sizeof(%s) - 1);\n", clean_dest, val_to_copy, clean_dest);
                    printf("    %s[sizeof(%s) - 1] = '\\0';\n", clean_dest, clean_dest);
                }
            }
        }
        free(clean_dest);
        free(clean_src);
        free(fmt_src);
    }
    ;

open_stmt:
    T_OPEN open_mode T_IDENTIFIER
    {
        char *clean_name = sanitize_identifier($3);
        Symbol *f = symtab_lookup_file(clean_name);
        if (!f) {
            fprintf(stderr, "Erro Semântico: Arquivo '%s' no OPEN não declarado no FILE-CONTROL.\n", $3);
        } else {
            const char *fname = (f && f->assign_name) ? f->assign_name : "\"ARQUIVO.txt\"";
            if ($2 == T_OUTPUT) {
                printf("    file_%s = fopen(%s, \"w\");\n", clean_name, fname);
            } else {
                printf("    file_%s = fopen(%s, \"r\");\n", clean_name, fname);
            }
        }
        free(clean_name);
    }
    ;

open_mode:
    T_INPUT { $$ = T_INPUT; }
    | T_OUTPUT { $$ = T_OUTPUT; }
    ;

close_stmt:
    T_CLOSE T_IDENTIFIER
    {
        char *clean_name = sanitize_identifier($2);
        Symbol *f = symtab_lookup_file(clean_name);
        if (!f) {
            fprintf(stderr, "Erro Semântico: Arquivo '%s' no CLOSE não declarado no FILE-CONTROL.\n", $2);
        } else {
            printf("    if (file_%s) { fclose(file_%s); file_%s = NULL; }\n", clean_name, clean_name, clean_name);
        }
        free(clean_name);
    }
    ;

read_stmt:
    T_READ T_IDENTIFIER T_INTO T_IDENTIFIER T_AT_END
    {
        char *clean_file = sanitize_identifier($2);
        printf("    {\n");
        printf("        char _line_buf[512];\n");
        printf("        if (file_%s == NULL || fgets(_line_buf, sizeof(_line_buf), file_%s) == NULL) {\n", clean_file, clean_file);
        free(clean_file);
    }
    statement_list
    {
        char *clean_file = sanitize_identifier($2);
        char *clean_rec = sanitize_identifier($4);
        printf("        } else {\n");
        emit_read_fields(clean_file, clean_rec);
        free(clean_file);
        free(clean_rec);
    }
    read_not_at_end_opt
    {
        printf("        }\n");
        printf("    }\n");
    }
    T_END_READ
    | T_READ T_IDENTIFIER T_AT_END
    {
        char *clean_file = sanitize_identifier($2);
        printf("    {\n");
        printf("        char _line_buf[512];\n");
        printf("        if (file_%s == NULL || fgets(_line_buf, sizeof(_line_buf), file_%s) == NULL) {\n", clean_file, clean_file);
        free(clean_file);
    }
    statement_list
    {
        char *clean_file = sanitize_identifier($2);
        printf("        } else {\n");
        emit_read_fields(clean_file, NULL);
        free(clean_file);
    }
    read_not_at_end_opt
    {
        printf("        }\n");
        printf("    }\n");
    }
    T_END_READ
    ;

read_not_at_end_opt:
    /* vazio */
    | T_NOT_AT_END statement_list
    ;

write_stmt:
    T_WRITE T_IDENTIFIER
    {
        char *clean_name = sanitize_identifier($2);
        Symbol *rec = symtab_lookup_var(clean_name);
        const char *target_file = (rec && rec->parent_file) ? rec->parent_file : NULL;

        if (!target_file) {
            if (symtab_lookup_file("ARQUIVO_CADASTRO")) target_file = "ARQUIVO_CADASTRO";
            else if (symtab_lookup_file("ARQUIVO_ENT")) target_file = "ARQUIVO_ENT";
        }

        if (target_file) {
            Symbol *fields[128];
            int count = symtab_get_record_fields(clean_name, fields, 128);
            if (count == 0) {
                count = symtab_get_file_fields(target_file, fields, 128);
            }
            printf("    if (file_%s) {\n", target_file);
            for (int i = 0; i < count; i++) {
                Symbol *f = fields[i];
                int sz = f->size > 0 ? f->size : 1;
                if (f->type == TYPE_NUMERIC) {
                    printf("        fprintf(file_%s, \"%%0%d.0f\", %s);\n", target_file, sz, f->name);
                } else {
                    printf("        fprintf(file_%s, \"%%-%ds\", %s);\n", target_file, sz, f->name);
                }
            }
            printf("        fprintf(file_%s, \"\\n\");\n", target_file);
            printf("    }\n");
        }
        free(clean_name);
    }
    ;

perform_stmt:
    T_PERFORM T_IDENTIFIER
    {
        char *clean_name = sanitize_identifier($2);
        printf("    %s();\n", clean_name);
        free(clean_name);
    }
    | T_PERFORM T_IDENTIFIER T_UNTIL condition
    {
        char *clean_name = sanitize_identifier($2);
        printf("    while (!(%s)) {\n", $4);
        printf("        %s();\n", clean_name);
        printf("    }\n");
        free(clean_name);
        free($4);
    }
    | T_PERFORM T_VARYING T_IDENTIFIER T_FROM val_operand T_BY val_operand T_UNTIL condition
    {
        char *clean_var = sanitize_identifier($3);
        char *clean_from = sanitize_identifier($5);
        char *clean_by = sanitize_identifier($7);

        printf("    for (%s = %s; !(%s); %s += %s) {\n", clean_var, clean_from, $9, clean_var, clean_by);

        free(clean_var);
        free(clean_from);
        free(clean_by);
        free($9);
    }
    statement_list T_END_PERFORM
    {
        printf("    }\n");
    }
    | T_PERFORM T_UNTIL condition
    {
        printf("    while (!(%s)) {\n", $3);
        free($3);
    }
    statement_list T_END_PERFORM
    {
        printf("    }\n");
    }
    ;

stop_stmt:
    T_STOP T_RUN
    {
        printf("    exit(0);\n");
    }
    ;

exit_stmt:
    T_EXIT
    {
        printf("    return;\n");
    }
    ;

if_stmt:
    T_IF condition
    {
        int cur_label = ++label_counter;
        push_if_frame(cur_label);
        printf("    if (%s) {\n", $2);
        free($2);
    }
    statement_list else_clause_opt if_end_opt
    {
        pop_if_frame();
        printf("    }\n");
    }
    ;

if_end_opt:
    /* vazio: permite IF implícito encerrado por END-PERFORM ou ponto */
    | T_END_IF
    ;

else_clause_opt:
    /* vazio */ %prec LOWER_THAN_ELSE
    | T_ELSE
    {
        printf("    } else {\n");
    }
    statement_list
    ;

add_stmt:
    T_ADD val_operand T_TO target_operand
    {
        char *clean_dest = sanitize_identifier($4);
        char *clean_src = sanitize_identifier($2);
        char base_src[128];
        sscanf(clean_src, "%127[^\\[]", base_src);
        Symbol *src = symtab_lookup_var(base_src);

        if (digits_only(clean_src) || (src && src->type == TYPE_NUMERIC)) {
            printf("    %s += %s;\n", clean_dest, clean_src);
        } else {
            char *fmt_src = format_literal($2);
            printf("    %s += atof(%s);\n", clean_dest, fmt_src);
            free(fmt_src);
        }
        free(clean_dest);
        free(clean_src);
    }
    ;

compute_stmt:
    T_COMPUTE target_operand assign_op expr
    {
        char *clean_dest = sanitize_identifier($2);
        printf("    %s = %s;\n", clean_dest, $4);
        free(clean_dest);
    }
    ;

assign_op:
    T_EQUAL_OP
    | T_EQUAL
    ;

target_operand:
    T_IDENTIFIER { $$ = sanitize_identifier($1); }
    | T_IDENTIFIER T_LPAREN T_IDENTIFIER T_RPAREN
    {
        char *clean_base = sanitize_identifier($1);
        char *clean_idx = sanitize_identifier($3);
        char buf[256];
        snprintf(buf, sizeof(buf), "%s[(int)%s]", clean_base, clean_idx);
        $$ = strdup(buf);
        free(clean_base);
        free(clean_idx);
    }
    | T_IDENTIFIER T_LPAREN numeric_value T_RPAREN
    {
        char *clean_base = sanitize_identifier($1);
        char buf[256];
        snprintf(buf, sizeof(buf), "%s[(int)%s]", clean_base, $3);
        $$ = strdup(buf);
        free(clean_base);
    }
    ;

val_operand:
    target_operand     { $$ = $1; }
    | numeric_value     { $$ = $1; }
    | T_STRING_LITERAL  { $$ = $1; }
    | T_ZEROS           { $$ = "0"; }
    | T_SPACES          { $$ = "\" \""; }
    ;

condition:
    val_operand rel_op val_operand
    {
        char *clean1 = sanitize_identifier($1);
        char *clean3 = sanitize_identifier($3);
        char base1[128], base3[128];
        sscanf(clean1, "%127[^\\[]", base1);
        sscanf(clean3, "%127[^\\[]", base3);

        Symbol *sym1 = symtab_lookup_var(base1);
        Symbol *sym3 = symtab_lookup_var(base3);
        char *fmt1 = format_literal($1);
        char *fmt3 = format_literal($3);

        char buf[512];

        if ((sym1 && sym1->type != TYPE_NUMERIC) || (sym3 && sym3->type != TYPE_NUMERIC) || $1[0] == '\'' || $3[0] == '\'') {
            const char *val1 = (sym1 || digits_only(clean1) || strchr(clean1, '[')) ? clean1 : fmt1;
            const char *val3 = (sym3 || digits_only(clean3) || strchr(clean3, '[')) ? clean3 : fmt3;
            snprintf(buf, sizeof(buf), "strcmp(%s, %s) %s 0", val1, val3, $2);
        } else {
            snprintf(buf, sizeof(buf), "%s %s %s", clean1, $2, clean3);
        }

        $$ = strdup(buf);
        free(clean1);
        free(clean3);
        free(fmt1);
        free(fmt3);
    }
    | condition T_AND condition
    {
        char buf[512];
        snprintf(buf, sizeof(buf), "(%s) && (%s)", $1, $3);
        $$ = strdup(buf);
    }
    | condition T_OR condition
    {
        char buf[512];
        snprintf(buf, sizeof(buf), "(%s) || (%s)", $1, $3);
        $$ = strdup(buf);
    }
    | T_LPAREN condition T_RPAREN
    {
        char buf[512];
        snprintf(buf, sizeof(buf), "(%s)", $2);
        $$ = strdup(buf);
    }
    ;

rel_op:
    T_EQUAL        { $$ = "=="; }
    | T_EQUAL_OP   { $$ = "=="; }
    | T_GREATER_OP { $$ = ">"; }
    | T_LESS_OP    { $$ = "<"; }
    | T_GE_OP      { $$ = ">="; }
    | T_LE_OP      { $$ = "<="; }
    | T_NE_OP      { $$ = "!="; }
    ;

expr:
    term
    | expr T_PLUS term
    {
        char buf[256];
        snprintf(buf, sizeof(buf), "%s + %s", $1, $3);
        $$ = strdup(buf);
    }
    | expr T_MINUS term
    {
        char buf[256];
        snprintf(buf, sizeof(buf), "%s - %s", $1, $3);
        $$ = strdup(buf);
    }
    ;

term:
    factor
    | term T_ASTERISK factor
    {
        char buf[256];
        snprintf(buf, sizeof(buf), "%s * %s", $1, $3);
        $$ = strdup(buf);
    }
    | term T_SLASH factor
    {
        char buf[256];
        snprintf(buf, sizeof(buf), "%s / %s", $1, $3);
        $$ = strdup(buf);
    }
    ;

factor:
    val_operand
    {
        char *clean_val = sanitize_identifier($1);
        $$ = strdup(clean_val);
        free(clean_val);
    }
    | T_LPAREN expr T_RPAREN
    {
        char buf[256];
        snprintf(buf, sizeof(buf), "(%s)", $2);
        $$ = strdup(buf);
    }
    ;

%%

void yyerror(const char *s) {
    fprintf(stderr, "Erro Sintático/Semântico na linha %d perto de '%s': %s\n", line_num, yytext, s);
}
