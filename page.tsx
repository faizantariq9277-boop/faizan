"use client";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";
import { useLang } from "@/lib/LangProvider";

export default function ResetPage() {
  const { t } = useLang();
  const router = useRouter();
  const [password, setPassword] = useState("");
  const [msg, setMsg] = useState("");
  const [busy, setBusy] = useState(false);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    const { error } = await createClient().auth.updateUser({ password });
    setBusy(false);
    if (error) return setMsg(error.message);
    setMsg(t("passwordSaved"));
    setTimeout(() => router.replace("/"), 800);
  }

  return (
    <main className="min-h-screen flex items-center justify-center p-4">
      <form onSubmit={onSubmit} className="card3d w-full max-w-sm p-6 space-y-4">
        <h1 className="text-xl font-bold neon-text">{t("newPassword")}</h1>
        <input className="input-neon" type="password" required minLength={6} placeholder={t("newPassword")} value={password} onChange={(e) => setPassword(e.target.value)} />
        {msg && <p className="text-cyan-300 text-sm">{msg}</p>}
        <button className="btn-neon w-full" disabled={busy}>{busy ? t("loading") : t("savePassword")}</button>
      </form>
    </main>
  );
}
