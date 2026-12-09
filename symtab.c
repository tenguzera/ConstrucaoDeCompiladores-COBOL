#include "symtab.h"

static Symbol *symbol_table = NULL;
static Label *label_table = NULL;

void symtab_init(void) {
    symbol_table = NULL;
    label_table = NULL;
}

Symbol* symtab_insert_var(const char *name, int level, DataType type, int size, int decimals, const char *value, const char *parent_file, int is_group) {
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
    sym->assign_name = NULL;
    sym->parent_file = parent_file ? strdup(parent_file) : NULL;
    sym->is_group = is_group;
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
    sym->parent_file = NULL;
    sym->is_group = 0;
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

/* Como symbol_table é inserida no início (LIFO), coletamos e invertemos para manter a ordem do COBOL */
int symtab_get_file_fields(const char *file_name, Symbol **out_fields, int max_fields) {
    Symbol *temp[256];
    int count = 0;
    Symbol *curr = symbol_table;

    while (curr && count < 256) {
        if (curr->type != TYPE_FILE && !curr->is_group && curr->parent_file &&
            strcmp(curr->parent_file, file_name) == 0) {
            temp[count++] = curr;
        }
        curr = curr->next;
    }

    int out_count = 0;
    for (int i = count - 1; i >= 0 && out_count < max_fields; i--) {
        out_fields[out_count++] = temp[i];
    }
    return out_count;
}

int symtab_get_record_fields(const char *record_name, Symbol **out_fields, int max_fields) {
    /* Primeiro reconstrói a lista na ordem de declaração */
    Symbol *all[512];
    int total = 0;
    Symbol *curr = symbol_table;
    while (curr && total < 512) {
        if (curr->type != TYPE_FILE) {
            all[total++] = curr;
        }
        curr = curr->next;
    }

    /* Encontra o registro na ordem direta */
    int rec_idx = -1;
    for (int i = total - 1; i >= 0; i--) {
        if (strcmp(all[i]->name, record_name) == 0) {
            rec_idx = i;
            break;
        }
    }
    if (rec_idx < 0) return 0;

    int rec_level = all[rec_idx]->level;
    int out_count = 0;

    /* Se o próprio item não for grupo, retorna ele mesmo */
    if (!all[rec_idx]->is_group) {
        if (max_fields > 0) out_fields[out_count++] = all[rec_idx];
        return out_count;
    }

    /* Percorre os itens subsequentes com nível maior que rec_level */
    for (int i = rec_idx - 1; i >= 0 && out_count < max_fields; i--) {
        if (all[i]->level <= rec_level) break;
        if (!all[i]->is_group) {
            out_fields[out_count++] = all[i];
        }
    }
    return out_count;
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
        if (tmp->assign_name) free(tmp->assign_name);
        if (tmp->parent_file) free(tmp->parent_file);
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
