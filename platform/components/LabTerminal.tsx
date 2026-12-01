'use client';

import { useState, useEffect, useRef } from 'react';

type LabState =
  | { status: 'idle' }
  | { status: 'starting' }
  | { status: 'running'; containerId: string; name: string; port: number }
  | { status: 'stopping' }
  | { status: 'error'; message: string };

type StartResponse = { containerId: string; name: string; port: number; error?: string };

export function LabTerminal() {
  const [lab, setLab] = useState<LabState>({ status: 'idle' });
  const pollRef = useRef<ReturnType<typeof setInterval> | null>(null);

  useEffect(() => {
    return () => {
      if (pollRef.current) clearInterval(pollRef.current);
    };
  }, []);

  async function startLab() {
    setLab({ status: 'starting' });
    try {
      const res = await fetch('/api/labs', { method: 'POST' });
      const data = (await res.json()) as StartResponse;
      if (!res.ok) throw new Error(data.error ?? 'failed to start lab container');

      const { containerId, name, port } = data;
      setLab({ status: 'running', containerId, name, port });

      pollRef.current = setInterval(async () => {
        try {
          const r = await fetch(`/api/labs/${name}`);
          if (!r.ok) {
            setLab({ status: 'idle' });
            if (pollRef.current) clearInterval(pollRef.current);
          }
        } catch {
          // transient network error — keep polling
        }
      }, 5000);
    } catch (err) {
      setLab({
        status: 'error',
        message: err instanceof Error ? err.message : String(err),
      });
    }
  }

  async function stopLab() {
    if (lab.status !== 'running') return;
    const { name } = lab;
    if (pollRef.current) clearInterval(pollRef.current);
    setLab({ status: 'stopping' });
    try {
      await fetch(`/api/labs/${name}`, { method: 'DELETE' });
    } catch {
      // best-effort stop
    }
    setLab({ status: 'idle' });
  }

  return (
    <div className="space-y-4">
      <div
        className="flex items-start gap-2 rounded-xl px-4 py-3 text-sm"
        style={{
          background: 'rgba(192,125,20,0.09)',
          border: '1px solid rgba(192,125,20,0.25)',
          color: 'var(--color-amber)',
        }}
      >
        <span className="mt-0.5 shrink-0 font-bold">!</span>
        <span>
          Requires Docker running locally and the lab image built first:{' '}
          <code
            className="mono rounded px-1 py-0.5"
            style={{ background: 'rgba(192,125,20,0.12)', fontSize: '0.82em' }}
          >
            cd lab && docker build -t kube-dojo-lab .
          </code>
        </span>
      </div>

      {lab.status === 'idle' && (
        <button onClick={startLab} className="btn-primary px-5 py-2.5 text-sm font-medium">
          Start Lab
        </button>
      )}

      {lab.status === 'starting' && (
        <div className="flex items-center gap-3 text-sm" style={{ color: 'var(--color-dim)' }}>
          <Spinner />
          <span>Starting lab container…</span>
        </div>
      )}

      {lab.status === 'running' && (
        <div className="space-y-3">
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-2 text-sm" style={{ color: 'var(--color-dim)' }}>
              <span
                style={{
                  width: '0.5rem',
                  height: '0.5rem',
                  borderRadius: '50%',
                  background: '#22c55e',
                  display: 'inline-block',
                }}
              />
              Lab running on port {lab.port}
            </div>
            <button
              onClick={stopLab}
              className="rounded-xl px-4 py-1.5 text-sm font-medium transition-colors"
              style={{
                color: 'var(--color-red)',
                background: 'rgba(216,74,95,0.08)',
                border: '1px solid rgba(216,74,95,0.2)',
              }}
            >
              Stop Lab
            </button>
          </div>
          <div
            className="overflow-hidden rounded-2xl"
            style={{ boxShadow: '0 22px 50px -26px rgba(15,27,45,0.7)' }}
          >
            <iframe
              src={`http://localhost:${lab.port}`}
              title="Lab Terminal"
              style={{
                width: '100%',
                height: '500px',
                border: 'none',
                background: '#0f1b2d',
                display: 'block',
                borderRadius: '1rem',
              }}
            />
          </div>
        </div>
      )}

      {lab.status === 'stopping' && (
        <div className="flex items-center gap-3 text-sm" style={{ color: 'var(--color-dim)' }}>
          <Spinner />
          <span>Stopping lab…</span>
        </div>
      )}

      {lab.status === 'error' && (
        <div className="space-y-2">
          <div
            className="rounded-xl px-4 py-3 text-sm"
            style={{
              color: 'var(--color-red)',
              background: 'rgba(216,74,95,0.09)',
              border: '1px solid rgba(216,74,95,0.22)',
            }}
          >
            {lab.message}
          </div>
          <button
            onClick={() => setLab({ status: 'idle' })}
            className="text-sm transition-colors"
            style={{ color: 'var(--color-dim)' }}
          >
            Try again
          </button>
        </div>
      )}
    </div>
  );
}

function Spinner() {
  return (
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      style={{ width: '1rem', height: '1rem', color: 'var(--color-accent)', animation: 'spin 1s linear infinite' }}
    >
      <style>{`@keyframes spin { to { transform: rotate(360deg); } }`}</style>
      <circle
        cx="12"
        cy="12"
        r="10"
        stroke="currentColor"
        strokeWidth="4"
        style={{ opacity: 0.25 }}
      />
      <path
        fill="currentColor"
        style={{ opacity: 0.75 }}
        d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"
      />
    </svg>
  );
}
