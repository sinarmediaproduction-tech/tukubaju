export const rupiah = (n: number) =>
  'Rp' + new Intl.NumberFormat('id-ID').format(n);

// Harga setelah diskon (pembulatan sama dengan di database)
export const afterDisc = (n: number, d?: number | null) => Math.floor((n * (100 - (d ?? 0)) + 50) / 100);
