#include "symtab.h"

static Symbol *symbol_table = NULL;
static Label *label_table = NULL;

void symtab_init(void) {
    symbol_table = NULL;
    label_table = NULL;
}

Symbol* symtab_insert_var(const char *name, int level, DataType type, int size, int decimals, const char *value) {
    Symbol *existing = symtab_lookup_var(name);
    if (existing) {
        fprintf(stderr, "Erro Semântico: Variável '%s' já declarada na linha ou escopo anterior.\n", name);
        return existing;
    }

    Symbol *sym = (Symbol*) malloc(sizeof(Symbol));
    sym->name = strdup(name);
    sym->level = level;
    sym->type = type;
    sym->size = size;
    sym->decimal_places = decimals;
    sym->value = value ? strdup(value) : NULL;
    sym->next = symbol_table;
    symbol_table = sym;

    return sym;
}

Symbol* symtab_insert_file(const char *name, const char *assign_name) {
    Symbol *existing = symtab_lookup_file(name);
    if (existing) return existing;

    Symbol *sym = (Symbol*) malloc(sizeof(Symbol));
    sym->name = strdup(name);
    sym->level = 0;
    sym->type = TYPE_FILE;
    sym->size = 0;
    sym->decimal_places = 0;
    sym->value = NULL;
    sym->assign_name = assign_name ? strdup(assign_name) : NULL;
    sym->next = symbol_table;
    symbol_table = sym;

    return sym;
}

Symbol* symtab_lookup_var(const char *name) {
    Symbol *curr = symbol_table;
    while (curr) {
        if (curr->type != TYPE_FILE && strcmp(curr->name, name) == 0) {
            return curr;
        }
        curr = curr->next;
    }
    return NULL;
}

Symbol* symtab_lookup_file(const char *name) {
    Symbol *curr = symbol_table;
    while (curr) {
        if (curr->type == TYPE_FILE && strcmp(curr->name, name) == 0) {
            return curr;
        }
        curr = curr->next;
    }
    return NULL;
}

Label* symtab_insert_label(const char *name) {
    Label *existing = symtab_lookup_label(name);
    if (existing) {
        return existing;
    }

    Label *lbl = (Label*) malloc(sizeof(Label));
    lbl->name = strdup(name);
    lbl->next = label_table;
    label_table = lbl;

    return lbl;
}

Label* symtab_lookup_label(const char *name) {
    Label *curr = label_table;
    while (curr) {
        if (strcmp(curr->name, name) == 0) {
            return curr;
        }
        curr = curr->next;
    }
    return NULL;
}

void semantic_check_move(const char *src_name, const char *dest_name, int is_str, int is_num) {
    Symbol *dest = symtab_lookup_var(dest_name);
    if (!dest) {
        fprintf(stderr, "Erro Semântico: Destino do MOVE '%s' não foi declarado.\n", dest_name);
        return;
    }

    if (!is_str && !is_num) {
        Symbol *src = symtab_lookup_var(src_name);
        if (!src) {
            fprintf(stderr, "Erro Semântico: Origem do MOVE '%s' não foi declarada.\n", src_name);
        }
    }
}

void symtab_free(void) {
    Symbol *curr_s = symbol_table;
    while (curr_s) {
        Symbol *tmp = curr_s;
        curr_s = curr_s->next;
        free(tmp->name);
        if (tmp->value) free(tmp->value);
        free(tmp);
    }
    symbol_table = NULL;

    Label *curr_l = label_table;
    while (curr_l) {
        Label *tmp = curr_l;
        curr_l = curr_l->next;
        free(tmp->name);
        free(tmp);
    }
    label_table = NULL;
}

void symtab_emit_prototypes(void) {
    Label *curr = label_table;
    printf("/* Protótipos de Funções */\n");
    while (curr) {
        printf("void %s(void);\n", curr->name);
        curr = curr->next;
    }
    printf("\n");
}