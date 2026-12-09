#ifndef SYMTAB_H
#define SYMTAB_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef enum {
    TYPE_NUMERIC,
    TYPE_ALPHANUMERIC,
    TYPE_EDITED,
    TYPE_FILE
} DataType;

typedef struct Symbol {
    char *name;
    int level;
    DataType type;
    int size;
    int decimal_places;
    char *value;
    char *assign_name;
    char *parent_file;   /* Nome do arquivo FD ao qual pertence (se estiver na FILE SECTION) */
    int is_group;        /* 1 se for item de grupo (sem PIC), 0 se for item elementar */
    struct Symbol *next;
} Symbol;

typedef struct Label {
    char *name;
    struct Label *next;
} Label;

/* Protótipos da Tabela de Símbolos */
void symtab_init(void);
Symbol* symtab_insert_var(const char *name, int level, DataType type, int size, int decimals, const char *value, const char *parent_file, int is_group);
Symbol* symtab_insert_file(const char *name, const char *assign_name);
Symbol* symtab_lookup_var(const char *name);
Symbol* symtab_lookup_file(const char *name);

/* Retorna os campos elementares de um arquivo (ou de um registro) na ordem de declaração */
int symtab_get_file_fields(const char *file_name, Symbol **out_fields, int max_fields);
int symtab_get_record_fields(const char *record_name, Symbol **out_fields, int max_fields);

Label* symtab_insert_label(const char *name);
Label* symtab_lookup_label(const char *name);

void semantic_check_move(const char *src_name, const char *dest_name, int is_str, int is_num);
void symtab_free(void);
void symtab_emit_prototypes(void);

#endif
