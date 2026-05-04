import { InviteOpenApp } from "./InviteOpenApp";

export default async function InvitePage({
  params,
}: {
  params: Promise<{ code: string }>;
}) {
  const { code } = await params;
  const trimmed = decodeURIComponent(code ?? "").trim();
  if (!trimmed) {
    return (
      <main style={{ fontFamily: "system-ui", padding: 24 }}>
        <p>Invalid invite link.</p>
      </main>
    );
  }

  return <InviteOpenApp code={trimmed} />;
}
