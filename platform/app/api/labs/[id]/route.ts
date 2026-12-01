import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { NextRequest, NextResponse } from 'next/server';

const execFileAsync = promisify(execFile);

const SAFE_ID = /^[a-zA-Z0-9_.-]+$/;

type InspectState = { Running: boolean; Status: string };
type InspectResult = { Id: string; Name: string; State: InspectState };

export async function GET(
  _req: NextRequest,
  { params }: { params: Promise<{ id: string }> },
) {
  const { id } = await params;
  if (!SAFE_ID.test(id)) {
    return NextResponse.json({ error: 'invalid container id' }, { status: 400 });
  }

  try {
    const { stdout } = await execFileAsync('docker', ['inspect', id]);
    const arr = JSON.parse(stdout) as InspectResult[];
    const data = arr[0];
    if (!data) {
      return NextResponse.json({ error: 'container not found' }, { status: 404 });
    }

    return NextResponse.json({
      id: data.Id,
      name: data.Name,
      running: data.State.Running,
      status: data.State.Status,
    });
  } catch {
    return NextResponse.json({ error: 'container not found' }, { status: 404 });
  }
}

export async function DELETE(
  _req: NextRequest,
  { params }: { params: Promise<{ id: string }> },
) {
  const { id } = await params;
  if (!SAFE_ID.test(id)) {
    return NextResponse.json({ error: 'invalid container id' }, { status: 400 });
  }

  try {
    await execFileAsync('docker', ['stop', id]);
    return NextResponse.json({ stopped: true });
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    return NextResponse.json({ error: msg }, { status: 500 });
  }
}
