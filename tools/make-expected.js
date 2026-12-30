'use strict';

// Makes ToiletKit/Tests/ToiletKitTests/Resources/expected.json with the Homey app's own protocol
// code, which is proven against the toilet. The Swift tests compare with it.
//   node tools/make-expected.js <folder of the Homey app>
// Every value below is made up.

const fs = require('fs');
const path = require('path');

const P = require(path.join(path.resolve(process.argv[2] || ''), 'lib', 'aquaclean-protocol.js'));

const LONG_PAYLOAD = 18;
const u16 = (n) => [n & 0xff, (n >> 8) & 0xff];
const u32 = (n) => [...u16(n & 0xffff), ...u16(Math.floor(n / 65536))];
const text = (s, n) => [...Buffer.from(s.padEnd(n, '\0'))];
const records = (list) => [list.length, ...list.flatMap(([id, value]) => [id, ...u32(value)])];

const requests = {
  status: { context: 1, procedure: 0x0d, args: P.buildSystemParameterPayload([0, 1, 2, 3, 4, 5, 6, 7]) },
  positions: { context: 1, procedure: 0x0d, args: P.buildSystemParameterPayload([11, 12, 13, 14]) },
  identification: { context: 0, procedure: 0x82, args: [] },
  commissioningDate: { context: 0, procedure: 0x86, args: [] },
  firmware: { context: 1, procedure: 0x0e, args: P.buildFirmwareVersionPayload() },
  descaling: { context: 1, procedure: 0x45, args: [] },
  filter: { context: 1, procedure: 0x59, args: P.FILTER_STATUS_PAYLOAD },
  counter18: { context: 1, procedure: 0x49, args: [18] },
  durations0: { context: 1, procedure: 0x4b, args: [0, 0] },
  errorHistory0: { context: 1, procedure: 0x4d, args: [0] },
  descalingHistory1page2: { context: 1, procedure: 0x4c, args: [1, 2] },
  readWaterTemperature: { context: 1, procedure: 0x53, args: P.buildProfileSettingPayload(0, 6) },
  readLightColour: { context: 1, procedure: 0x51, args: [2] },
  storeWaterTemperature: { context: 1, procedure: 0x54, args: P.buildProfileSettingWritePayload(0, 6, 5) },
  applyLightColour: { context: 1, procedure: 0x0b, args: P.buildCommonSettingWritePayload(2, 6) },
  storeLightColour: { context: 1, procedure: 0x52, args: P.buildCommonSettingWritePayload(2, 6) },
  startDescaling: { context: 1, procedure: 0x09, args: [6] },
  filterReplaced: { context: 1, procedure: 0x09, args: [47] },
};

const T = 1790000000;
const answers = {
  status: records([[0, 1], [1, 0], [2, 1], [3, 0], [4, 4], [5, 14], [6, 0x040b], [7, 3]]),
  positions: records([[11, 0], [12, 9], [13, 8], [14, 7]]),
  identification: [...text('146.000.00.1', 12), ...text('HB0000EU000000', 20), ...text('01.01.2020', 10), ...text('AquaClean Mera Comfort', 40)],
  commissioningDate: text('02.02.2020', 10),
  firmware: [12, ...P.FIRMWARE_COMPONENT_IDS.flatMap((id) => [id, ...Buffer.from('30'), ...u16(200 + id)])],
  descaling: [3, ...u16(121), ...u16(14), 1, ...u32(T), ...u32(T - 86400), ...u16(7)],
  filter: records([[0, 3], [1, 121], [2, 14], [3, 1], [7, 102], [8, T], [9, T - 500], [10, 2]]),
  counter18: [...u32(70000), 0],
  durations0: [300, 41, 21, ...Array(22).fill(0)].flatMap(u16),
  errorHistory0: [...u32(T), ...u16(0x040b), ...u32(T - 900), ...u16(0x0501), ...Array(6).fill(0), 1],
  descalingHistory1page2: [...u32(T), ...u32(T - 1000), ...u32(0), 1, 0],
  readWaterTemperature: u16(3),
  readLightColour: u16(6),
  storeWaterTemperature: [],
  applyLightColour: [],
  storeLightColour: [],
  startDescaling: [],
  filterReplaced: [],
};

const answerMessage = ({ context, procedure }, result, status = 0) => {
  const body = Buffer.from([status, 1, context, procedure, result.length, ...result]);
  return P.buildCrcMessage(P.MESSAGE_ID_RESPONSE, 0xff, body);
};

const shortFrames = (message) => {
  const count = Math.ceil(message.length / 19);
  return Array.from({ length: count }, (_, i) => {
    const frame = Buffer.alloc(20);
    frame[0] = i === 0 ? 0x11 | ((count - 1) << 1) : 0x10 | (i << 1);
    // The top three bits are the frame type, 0 for these.
    frame[0] &= 0x1f;
    message.copy(frame, 1, i * 19, (i + 1) * 19);
    return frame;
  });
};

const longFrames = (message) => {
  const count = Math.ceil(message.length / LONG_PAYLOAD);
  return Array.from({ length: count }, (_, i) => {
    const frame = Buffer.alloc(20);
    frame[0] = (i === 0 ? 1 : 2) << 5;
    frame[1] = i === 0 ? count : i;
    message.copy(frame, 2, i * LONG_PAYLOAD, (i + 1) * LONG_PAYLOAD);
    return frame;
  });
};

// Runs the Homey code against the made-up answer: what it writes and what it understands.
async function run(name, frames) {
  const written = [];
  let sent = 0;
  const wire = P.buildLegacyFrames(P.buildRequestMessage({ ...requests[name], args: Buffer.from(requests[name].args) }));
  const protocol = new P.AquaCleanProtocol({
    writePrimary: (frame) => onWrite(0, frame),
    writeContinuation: (frame, index) => onWrite(index, frame),
  });
  const deliver = () => frames.forEach((frame) => protocol.queueNotification('x', frame).catch(() => {}));
  function onWrite(channel, frame) {
    written.push({ channel, hex: frame.toString('hex') });
    if ((frame[0] >> 5) === 3) return;
    sent += 1;
    const last = sent === wire.length;
    setImmediate(() => {
      protocol.queueNotification('x', P.buildControlFrame(Buffer.from([(1 << sent) - 1])));
      if (last) deliver();
    });
  }
  const response = await protocol.request({ ...requests[name], args: Buffer.from(requests[name].args) });
  return { written, result: response.result.toString('hex') };
}

(async () => {
  const cases = [];
  for (const name of Object.keys(requests)) {
    const message = answerMessage(requests[name], answers[name]);
    const kinds = [['long', longFrames(message)]];
    if (message.length <= 76) kinds.push(['short', shortFrames(message)]);
    for (const [kind, frames] of kinds) {
      const { written, result } = await run(name, frames);
      cases.push({ name, kind, frames: frames.map((f) => f.toString('hex')), written, result });
    }
  }
  // Compared with the Homey app's own reading, so that a mistake above is seen here.
  const { state } = { state: P.decodeSystemParameters(Buffer.from(answers.status), [0, 1, 2, 3, 4, 5, 6, 7]) };
  const same = (a, b) => { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${JSON.stringify(a)} != ${JSON.stringify(b)}`); };
  same([state.userIsSitting, state.analShowerIsRunning, state.ladyShowerIsRunning, state.dryerIsRunning], [true, false, true, false]);
  same([state.descalingState, state.descalingDurationMinutes, state.lastErrorCode, state.serviceState], [4, 14, 0x040b, 3]);
  const descale = P.decodeStatisticsDescale(Buffer.from(answers.descaling));
  same([descale.daysUntilNextDescale, descale.daysUntilShowerRestricted, descale.lastDescaleAt, descale.lastDescalePromptAt, descale.numberOfDescaleCycles], [121, 14, T, T - 86400, 7]);
  const filter = P.decodeFilterStatus(Buffer.from(answers.filter));
  same([filter.daysUntilFilterChange, filter.lastFilterChangeAt, filter.filterChangeCount], [102, T, 2]);
  same(P.decodeDeviceIdentification(Buffer.from(answers.identification)), { sapNumber: '146.000.00.1', serialNumber: 'HB0000EU000000', productionDate: '01.01.2020', description: 'AquaClean Mera Comfort' });
  const firmware = P.decodeFirmwareVersions(Buffer.from(answers.firmware));
  same([firmware.main, firmware.components[14]], ['RS30.0 TS201', 'RS30.0 TS214']);

  const refusal = shortFrames(answerMessage(requests.errorHistory0, [], 0x80)).map((f) => f.toString('hex'));
  const file = path.join(__dirname, '..', 'ToiletKit', 'Tests', 'ToiletKitTests', 'Resources', 'expected.json');
  fs.writeFileSync(file, `${JSON.stringify({ time: T, refusal, cases }, null, 1)}\n`);
  console.log(`${cases.length} cases, frames per answer: ${cases.map((c) => `${c.name}/${c.kind}=${c.frames.length}`).join(' ')}`);
})().catch((error) => { console.error(error); process.exitCode = 1; });
