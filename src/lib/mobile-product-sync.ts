import "server-only";
import { prisma } from "@/lib/prisma";

/**
 * Sinkronkan stok produk dari Android ke gudang utama tenant.
 * Android mengirim stok absolut (total stok lokal), jadi baris stok gudang
 * utama (tanpa varian/batch) diset ke nilai itu — bukan ditambah.
 */
export async function syncProductStock(
  tenantId: string,
  productId: string,
  stock: number | null | undefined,
): Promise<void> {
  if (stock === null || stock === undefined) return;
  const qty = Math.max(0, Math.round(stock));
  try {
    const warehouse = await prisma.warehouse.findFirst({
      where: { tenantId, isActive: true },
      orderBy: { createdAt: "asc" },
      select: { id: true },
    });
    if (!warehouse) return;

    const existing = await prisma.productWarehouseStock.findFirst({
      where: {
        tenantId,
        warehouseId: warehouse.id,
        productId,
        variantId: null,
        batchId: null,
      },
      select: { id: true },
    });

    if (existing) {
      await prisma.productWarehouseStock.update({
        where: { id: existing.id },
        data: { qty },
      });
    } else if (qty > 0) {
      await prisma.productWarehouseStock.create({
        data: {
          tenantId,
          warehouseId: warehouse.id,
          productId,
          qty,
        },
      });
    }
  } catch (e) {
    // Jangan gagalkan simpan produk hanya karena stok gudang bermasalah.
    console.warn("[mobile] gagal sinkron stok produk", e);
  }
}

/**
 * Android hanya mengirim nama satuan (mis. "pcs"), bukan unitId.
 * Cocokkan ke ProductUnit milik tenant supaya satuan di website ikut terisi.
 */
export async function resolveUnitIdByName(
  tenantId: string,
  unitName: string | null | undefined,
): Promise<string | null> {
  const name = (unitName ?? "").trim();
  if (!name) return null;
  try {
    const unit = await prisma.productUnit.findFirst({
      where: { tenantId, name: { equals: name, mode: "insensitive" } },
      select: { id: true },
    });
    return unit?.id ?? null;
  } catch {
    return null;
  }
}

/** true bila error Prisma adalah pelanggaran unique constraint (P2002). */
export function isUniqueViolation(error: unknown): boolean {
  return (
    typeof error === "object" &&
    error !== null &&
    (error as { code?: string }).code === "P2002"
  );
}
