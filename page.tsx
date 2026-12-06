"use client";
import { useState } from "react";
import Link from "next/link";
import { createClient } from "@/lib/supabase/client";
import { useLang } from "@/lib/LangProvider";

export default function ForgotPage() {
  const { t } = useLang();
  const [email, setEmail] = useState("");
  const [msg, setMsg] = useState("");
  const [busy, setBusy] = useState(false);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    const { error } = await createClient().auth.resetPasswordForEmail(email, {
      redirectTo: `${window.location.origin}/auth/callback?next=/reset-password`,
    });
    setBusy(false);
    setMsg(error ? error.message : t("resetSent"));
  }

  return (
    <main className="min-h-screen flex items-center justify-center p-4">
      <form onSubmit={onSubmit} className="card3d w-full max-w-sm p-6 space-y-4">
        <h1 className="text-xl font-bold neon-text">{t("forgot")}</h1>
        <input className="input-neon" type="email" required placeholder={t("email")} value={email} onChange={(e) => setEmail(e.target.value)} />
        {msg && <p className="text-cyan-300 text-sm">{msg}</p>}
        <button className="btn-neon w-full" disabled={busy}>{busy ? t("loading") : t("sendLink")}</button>
        <Link href="/login" className="block text-center text-sm text-purple-300">{t("login")}</Link>
      </form>
    </main>
  );
}
