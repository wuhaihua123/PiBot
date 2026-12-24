export interface RateLimitBinding {
  limit(input: { key: string }): Promise<{ success: boolean }>;
}
export interface RelayEnv {
  ROOMS: DurableObjectNamespace;
  CONNECTION_LIMITER?: RateLimitBinding;
  PUSH_LIMITER?: RateLimitBinding;
  PUSH_IP_LIMITER?: RateLimitBinding;
  PUSH_TOKEN_LIMITER?: RateLimitBinding;
  EXPO_ACCESS_TOKEN?: string;
  HARMONY_PUSH_PROJECT_ID?: string;
  HARMONY_PUSH_ACCESS_TOKEN?: string;
  /** Raw AGC Service Account JSON string for signing Huawei Push Kit REST v3 JWTs (PS256). */
  HARMONY_PUSH_SERVICE_ACCOUNT_JSON?: string;
  /** Aggregate connection counts; absent in the in-memory test environment. */
  STATS?: DurableObjectNamespace;
  STATS_TOKEN?: string;
}
