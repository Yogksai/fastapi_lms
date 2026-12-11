import http from 'k6/http';

const BASE = __ENV.BASE_URL || 'http://localhost:8090';

export const options = {
  summaryTrendStats: ['med', 'p(95)', 'p(99)', 'max'],
  scenarios: {
    reads: {
      executor: 'constant-arrival-rate',
      rate: Number(__ENV.RATE || 150),
      timeUnit: '1s',
      duration: `${__ENV.DURATION || 90}s`,
      preAllocatedVUs: 50,
      maxVUs: 1000,
    },
  },
};

export default function () {
  http.get(`${BASE}/v1/courses?limit=20`, { timeout: '10s' });
}

export function handleSummary(data) {
  return { [__ENV.SUMMARY]: JSON.stringify(data.metrics) };
}
