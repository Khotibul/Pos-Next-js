import { prisma } from "@/lib/prisma";
import { getMobileContext } from "@/lib/auth/mobile-token";
import { withApiHandler, apiOk } from "@/lib/api-response";

export const runtime = "nodejs";

type Params = { params: Promise<{ id: string }> };

// DELETE /api/mobile/purchases/:id
// Dihapus dari aplikasi mobile (pembelian salah catat); item mengikuti
// karena dihapus dalam transaksi yang sama.
export const DELETE = withApiHandler(async (req: Request, ctx: Params) => {
  const auth = await getMobileContext(req);
  const { id } = await ctx.params;

  const existing = await prisma.purchaseOrder.findFirst({
    where: { id, tenantId: auth.tenantId },
    select: { id: true },
  });
  if (!existing) {
    return Response.json(
      { ok: false, code: "NOT_FOUND", message: "Pembelian tidak ditemukan." },
      { status: 404 },
    );
  }

  await prisma.$transaction([
    prisma.purchaseOrderItem.deleteMany({ where: { purchaseOrderId: id } }),
    prisma.purchaseOrder.delete({ where: { id } }),
  ]);

  return apiOk({ id, deleted: true });
});
