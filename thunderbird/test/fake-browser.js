/** As much of Thunderbird's `browser` as the job logic needs. */
export function fakeBrowser({ connection, raw = async () => new Blob(['Subject: x\r\n\r\n']), allowed = true } = {}) {
  const area = (data) => ({
    data,
    async get(key) {
      const copy = structuredClone(data);
      return key === null ? copy : key in copy ? { [key]: copy[key] } : {};
    },
    async set(values) {
      Object.assign(data, structuredClone(values));
    },
    async remove(keys) {
      for (const k of [keys].flat()) delete data[k];
    },
  });
  return {
    storage: { local: area(connection ? { connection } : {}), session: area({}) },
    permissions: { contains: async () => allowed },
    messages: { getRaw: raw },
    runtime: { getPlatformInfo: async () => ({}) },
  };
}
