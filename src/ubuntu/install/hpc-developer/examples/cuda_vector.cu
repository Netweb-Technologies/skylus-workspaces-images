#include <cuda_runtime.h>
#include <cstdio>

__global__ void add(int *x) {
    x[threadIdx.x] += 1;
}

int main() {
    int *d = nullptr;
    int h[32] = {};

    if (cudaMalloc(&d, sizeof(h)) != cudaSuccess)
        return 1;

    if (cudaMemset(d, 0, sizeof(h)) != cudaSuccess)
        return 2;

    add<<<1,32>>>(d);

    if (cudaDeviceSynchronize() != cudaSuccess)
        return 3;

    if (cudaMemcpy(h, d, sizeof(h),
                   cudaMemcpyDeviceToHost) != cudaSuccess)
        return 4;

    for (int i=0; i<32; i++)
        if (h[i] != 1) return 5;

    cudaFree(d);

    printf("CUDA vector computation: PASS\n");
    return 0;
}
