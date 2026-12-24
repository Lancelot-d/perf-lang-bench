// k6 load test shared by the three implementations.
// Environment: TARGET, VUS, DURATION, N, LABEL (output file name in /results),
// RATE (requests per second; 0 or unset = closed loop with VUS virtual users).
//
// Closed loop (VUS) measures the maximum throughput, so a faster server simply
// runs hotter. A fixed RATE serves the same load to every server, so CPU
// usage compares efficiency directly.
import http from 'k6/http';
import { check } from 'k6';

const TARGET = __ENV.TARGET || 'http://python-api:8000';
const N = __ENV.N || '200000';
const LABEL = __ENV.LABEL || 'run';
const RATE = Number(__ENV.RATE || 0);
const DURATION = __ENV.DURATION || '60s';

export const options = {
  scenarios: {
    load: RATE > 0
      ? {
          executor: 'constant-arrival-rate',
          rate: RATE,
          timeUnit: '1s',
          duration: DURATION,
          preAllocatedVUs: 100,
          maxVUs: 400,
          gracefulStop: '0s',
        }
      : {
          executor: 'constant-vus',
          vus: Number(__ENV.VUS || 50),
          duration: DURATION,
          gracefulStop: '0s',
        },
  },
  summaryTrendStats: ['avg', 'med', 'p(95)', 'p(99)', 'max'],
};

export default function () {
  const res = http.get(`${TARGET}/primes/${N}`);
  check(res, { 'status is 200': (r) => r.status === 200 });
}

export function handleSummary(data) {
  return {
    [`/results/${LABEL}.json`]: JSON.stringify(data, null, 2),
  };
}
