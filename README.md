# ConstrucaoDeCompiladores-COBOL

Projeto para criação de um compilador para a linguagem COBOL, desenvolvido como parte da disciplina de Construção de Compiladores. O projeto foi desenvolvido em C, utilizando as ferramentas Flex e Bison para a análise léxica e sintática, respectivamente.

O compilador gera código em C, que pode ser compilado com o GCC para gerar um executável.

## Instalação

É necessário ter o Flex, o Bison e um compilador C instalado para utilizar o programa.


```
Ubuntu/Debian:
sudo apt update && sudo apt install flex bison gcc

Fedora / RHEL:
sudo dnf install flex bison gcc

Arch Linux:
sudo pacman -S flex bison gcc
```

Clone o Repositorio:
```
git clone https://github.com/tenguzera/ConstrucaoDeCompiladores-COBOL.git
cd ConstrucaoDeCompiladores-COBOL/
```
## Forma de Uso

```
make

./cobol2c programas/%NOME_DO_PROGRAMA%.cbl %PROGRAMA_COMPILADO%.c

gcc %PROGRAMA_COMPILADO%.c -o %PROGRAMA_COMPILADO%

./%PROGRAMA_COMPILADO%
```