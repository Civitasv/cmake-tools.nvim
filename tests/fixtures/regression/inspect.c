#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    FILE *output = fopen("observed.txt", "w");
    if (!output) return 1;
    fprintf(output, "%s|%s|%s\n", getenv("MODE"), argc > 1 ? argv[1] : "",
            argc > 2 ? argv[2] : "");
    fclose(output);
    return 0;
}
