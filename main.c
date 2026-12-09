#include <stdio.h>
#include <stdlib.h>
#include "symtab.h"

extern int yyparse(void);
extern FILE *yyin;

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "Uso: %s <arquivo_cobol.cob> [arquivo_saida.c]\n", argv[0]);
        return 1;
    }

    /* Abre o arquivo COBOL de entrada */
    FILE *file_in = fopen(argv[1], "r");
    if (!file_in) {
        perror("Erro ao abrir arquivo COBOL de entrada");
        return 1;
    }
    yyin = file_in;

    /* Se o usuário informou o arquivo de saída (ex: output.c), direciona o stdout */
    if (argc >= 3) {
        if (!freopen(argv[2], "w", stdout)) {
            perror("Erro ao criar o arquivo C de saída");
            fclose(file_in);
            return 1;
        }
    }

    symtab_init();

    int result = yyparse();

    symtab_free();

    if (yyin) {
        fclose(yyin);
    }

    return result;
}