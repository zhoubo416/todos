// Edge Function: 把大任务拆为可执行子任务(经 DeepSeek)
// DeepSeek key 来自环境变量 DEEPSEEK_API_KEY,绝不返回客户端。

import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const DEEPSEEK_URL = "https://api.deepseek.com/chat/completions";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  const apiKey = Deno.env.get("DEEPSEEK_API_KEY");
  if (!apiKey) {
    return new Response(
      JSON.stringify({ error: "服务端未配置 DEEPSEEK_API_KEY" }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }

  let title = "";
  let notes = "";
  try {
    const body = await req.json();
    title = (body.title ?? "").toString().trim();
    notes = (body.notes ?? "").toString().trim();
  } catch (_) {
    return new Response(
      JSON.stringify({ error: "请求体必须是 JSON" }),
      { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
  if (!title) {
    return new Response(
      JSON.stringify({ error: "缺少任务标题" }),
      { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }

  const prompt =
    `你是任务拆解助手。把下面这个任务拆成 3 到 8 个具体、可执行的小步骤。` +
    `只返回 JSON,格式为 {"subtasks": ["步骤1", "步骤2", ...]},不要有多余文字。\n` +
    `任务标题:${title}\n任务描述:${notes || "(无)"}`;

  try {
    const aiResp = await fetch(DEEPSEEK_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${apiKey}` },
      body: JSON.stringify({
        model: "deepseek-chat",
        messages: [{ role: "user", content: prompt }],
        response_format: { type: "json_object" },
        temperature: 0.3,
      }),
    });
    if (!aiResp.ok) {
      return new Response(
        JSON.stringify({ error: `AI 服务返回错误 ${aiResp.status}` }),
        { status: 502, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }
    const data = await aiResp.json();
    const content = data.choices?.[0]?.message?.content ?? "";
    const parsed = JSON.parse(content);
    const arr = parsed.subtasks;
    if (!Array.isArray(arr)) throw new Error("no subtasks");
    const subtasks = arr
      .map((s: unknown) => String(s).trim())
      .filter((s: string) => s.length > 0)
      .slice(0, 8);
    if (subtasks.length === 0) throw new Error("empty");
    return new Response(JSON.stringify({ subtasks }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (_) {
    return new Response(
      JSON.stringify({ error: "AI 返回格式异常,请重试或手动添加" }),
      { status: 502, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
});
