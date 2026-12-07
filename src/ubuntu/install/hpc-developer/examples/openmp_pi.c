#include <stdio.h>
#include <math.h>
#include <omp.h>

int main(void) {
    const long n = 1000000;
    double sum = 0.0;

    #pragma omp parallel for reduction(+:sum)
    for (long i = 0; i < n; ++i) {
        double x = (i + 0.5) / n;
        sum += 4.0 / (1.0 + x*x);
    }

    double pi = sum / n;
    printf("Pi = %.10f\n", pi);

    return fabs(pi - 3.141592653589793) > 1e-8;
}
