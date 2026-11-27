// CUDA smoke test for the ASUS ProArt P16 (N1X, sm_121).
// Adds two 16M-element vectors on the GPU and checks every result on the host.
// Prints "PASS <device> <ms>" and exits 0, or "FAIL <reason>" and exits 1.
#include <cstdio>
#include <cstdlib>
#include <cuda_runtime.h>

#define CHECK(call) do { cudaError_t e = (call); if (e != cudaSuccess) { \
    printf("FAIL %s: %s\n", #call, cudaGetErrorString(e)); return 1; } } while (0)

__global__ void add(const float *a, const float *b, float *c, int n) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) c[i] = a[i] + b[i];
}

int main() {
    const int n = 1 << 24;
    const size_t bytes = n * sizeof(float);
    cudaDeviceProp prop;
    CHECK(cudaGetDeviceProperties(&prop, 0));

    float *a = (float *)malloc(bytes), *b = (float *)malloc(bytes), *c = (float *)malloc(bytes);
    for (int i = 0; i < n; i++) { a[i] = i; b[i] = 2.0f * i; }

    float *da, *db, *dc;
    CHECK(cudaMalloc(&da, bytes)); CHECK(cudaMalloc(&db, bytes)); CHECK(cudaMalloc(&dc, bytes));
    CHECK(cudaMemcpy(da, a, bytes, cudaMemcpyHostToDevice));
    CHECK(cudaMemcpy(db, b, bytes, cudaMemcpyHostToDevice));

    cudaEvent_t t0, t1;
    CHECK(cudaEventCreate(&t0)); CHECK(cudaEventCreate(&t1));
    CHECK(cudaEventRecord(t0));
    add<<<(n + 255) / 256, 256>>>(da, db, dc, n);
    CHECK(cudaGetLastError());
    CHECK(cudaEventRecord(t1));
    CHECK(cudaEventSynchronize(t1));
    float ms = 0;
    CHECK(cudaEventElapsedTime(&ms, t0, t1));
    CHECK(cudaMemcpy(c, dc, bytes, cudaMemcpyDeviceToHost));

    for (int i = 0; i < n; i++)
        if (c[i] != 3.0f * i) { printf("FAIL c[%d] = %f, want %f\n", i, c[i], 3.0f * i); return 1; }
    printf("PASS %s (sm_%d%d) kernel %.3f ms\n", prop.name, prop.major, prop.minor, ms);
    return 0;
}
