CC = gcc
CFLAGS = -Wall -g
YACC = bison -d -y
LEX = flex

TARGET = cobol2c

OBJS = y.tab.o lex.yy.o symtab.o main.o

all: $(TARGET)

$(TARGET): $(OBJS)
	$(CC) $(CFLAGS) -o $(TARGET) $(OBJS)

y.tab.c y.tab.h: parser.y
	$(YACC) parser.y

lex.yy.c: lexer.l y.tab.h
	$(LEX) lexer.l

y.tab.o: y.tab.c
	$(CC) $(CFLAGS) -c y.tab.c

lex.yy.o: lex.yy.c
	$(CC) $(CFLAGS) -c lex.yy.c

symtab.o: symtab.c symtab.h
	$(CC) $(CFLAGS) -c symtab.c

main.o: main.c symtab.h
	$(CC) $(CFLAGS) -c main.c

clean:
	rm -f $(OBJS) y.tab.c y.tab.h lex.yy.c $(TARGET)

.PHONY: all clean