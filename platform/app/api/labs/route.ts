import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import path from 'node:path';
import { NextResponse } from 'next/server';

const execFileAsync = promisify(execFile);

const KUBE_DOJO_ROOT = path.resolve(process.cwd(), '..');
const IMAGE = 'kube-dojo-lab:latest';
const LABEL = 'kube-dojo=lab';

export async function POST() {
  const name = `kube-dojo-lab-${Date.now()}`;

  try {
    await execFileAsync('docker', [
      'run', '-d', '--rm', '--privileged',
      '-v', '/var/run/docker.sock:/var/run/docker.sock',
      '-v', `${KUBE_DOJO_ROOT}:/dojo:ro`,
      '-p', '0:7681',
      '--label', LABEL,
      '--name', name,
      IMAGE,
    ]);

    const { stdout: portOut } = await execFileAsync('docker', ['port', name, '7681']);
    const portMatch = portOut.trim().split('\n')[0]?.match(/:(\d+)$/);
    if (!portMatch) {
      await execFileAsync('docker', ['stop', name]).catch(() => {});
      return NextResponse.json({ error: 'could not determine assigned port' }, { status: 500 });
    }

    const port = parseInt(portMatch[1], 10);
    const { stdout: idOut } = await execFileAsync('docker', [
      'inspect', '--format', '{{.Id}}', name,
    ]);

    return NextResponse.json({ containerId: idOut.trim(), port, name });
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    return NextResponse.json({ error: msg }, { status: 500 });
  }
}

type ContainerRow = {
  ID: string;
  Names: string;
  Status: string;
  Ports: string;
};

export async function GET() {
  try {
    const { stdout } = await execFileAsync('docker', [
      'ps',
      '--filter', `label=${LABEL}`,
      '--format', '{{json .}}',
    ]);

    const containers = stdout
      .trim()
      .split('\n')
      .filter(Boolean)
      .map((line) => {
        const c = JSON.parse(line) as ContainerRow;
        const portMatch = c.Ports?.match(/(?:0\.0\.0\.0):(\d+)->7681/);
        return {
          id: c.ID,
          name: c.Names,
          status: c.Status,
          port: portMatch ? parseInt(portMatch[1], 10) : null,
        };
      });

    return NextResponse.json(containers);
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    return NextResponse.json({ error: msg }, { status: 500 });
  }
}
