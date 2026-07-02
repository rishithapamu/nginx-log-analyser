import { useState, useEffect, useRef } from "react";
import { LineChart, Line, XAxis, YAxis, Tooltip, ResponsiveContainer, Legend } from "recharts";

const API = "http://localhost:8000";

const STATUS_COLORS = { "2xx": "#00ff87", "3xx": "#60efff", "4xx": "#ffb347", "5xx": "#ff3e3e" };
const IP_COLORS = ["#00ff87", "#60efff", "#ffb347", "#ff6b6b", "#c084fc"];
const SEVERITY_COLORS = { high: "#ff3e3e", medium: "#ffb347", low: "#60efff" };

const isLocal = (ip) => {
  if (!ip) return false;
  const p = ip.split(".").map(Number);
  return p[0] === 10 || p[0] === 127 ||
    (p[0] === 172 && p[1] >= 16 && p[1] <= 31) ||
    (p[0] === 192 && p[1] === 168);
};

const LocalBadge = ({ ip, small }) => {
  const local = isLocal(ip);
  return (
    <span style={{
      fontSize: small ? 9 : 10,
      fontWeight: 700,
      padding: small ? "1px 4px" : "2px 6px",
      borderRadius: 3,
      letterSpacing: 1,
      background: local ? "#0d2a1a" : "#1a0d0d",
      color: local ? "#00ff87" : "#ff6b6b",
      border: `1px solid ${local ? "#00ff8744" : "#ff3e3e44"}`,
      flexShrink: 0,
    }}>
      {local ? "LOCAL" : "EXTERNAL"}
    </span>
  );
};

const globalStyle = `* { box-sizing: border-box; margin: 0; padding: 0; } body, html { height: 100%; overflow: hidden; }`;

export default function App() {
  const [summary, setSummary] = useState(null);
  const [anomalies, setAnomalies] = useState([]);
  const [timeseries, setTimeseries] = useState(null);
  const [windowMins, setWindowMins] = useState(60);
  const [logPath, setLogPath] = useState("/Users/rishithapamu/homeproject/nginx/install/logs/combined.log");
  const [messages, setMessages] = useState([]);
  const [input, setInput] = useState("");
  const [loading, setLoading] = useState(false);
  const [chatLoading, setChatLoading] = useState(false);
  const [loaded, setLoaded] = useState(false);
  const [tailing, setTailing] = useState(false);
  const [tailCount, setTailCount] = useState(0);
  const [uploadName, setUploadName] = useState("");
  const chatRef = useRef(null);
  const esRef = useRef(null);

  const fetchData = async () => {
    const [s, a, t] = await Promise.all([
      fetch(`${API}/summary?window=${windowMins}`).then(r => r.json()),
      fetch(`${API}/anomalies?window=${windowMins}`).then(r => r.json()),
      fetch(`${API}/timeseries?window=${windowMins}`).then(r => r.json()),
    ]);
    setSummary(s);
    setAnomalies(a.anomalies || []);
    setTimeseries(t);
  };

  const loadFromPath = async () => {
    setLoading(true);
    await fetch(`${API}/load?path=${encodeURIComponent(logPath)}`, { method: "POST" });
    await fetchData();
    setLoaded(true);
    setLoading(false);
  };

  const uploadFile = async (e) => {
    const file = e.target.files[0];
    if (!file) return;
    setLoading(true);
    setUploadName(file.name);
    const form = new FormData();
    form.append("file", file);
    await fetch(`${API}/upload`, { method: "POST", body: form });
    await fetchData();
    setLoaded(true);
    setLoading(false);
  };

  const startTail = async () => {
    setLoading(true);
    const res = await fetch(`${API}/tail/start?path=${encodeURIComponent(logPath)}`, { method: "POST" });
    const data = await res.json();
    if (data.error) { setLoading(false); return; }
    await fetchData();
    setLoaded(true);
    setTailing(true);
    setTailCount(data.existing_entries);
    setLoading(false);
    if (esRef.current) esRef.current.close();
    const es = new EventSource(`${API}/stream`);
    esRef.current = es;
    es.onmessage = () => setTailCount(c => { const n = c + 1; if (n % 10 === 0) fetchData(); return n; });
    es.onerror = () => { es.close(); setTailing(false); };
  };

  const stopTail = async () => {
    await fetch(`${API}/tail/stop`, { method: "POST" });
    if (esRef.current) { esRef.current.close(); esRef.current = null; }
    setTailing(false);
  };

  const sendChat = async () => {
    if (!input.trim()) return;
    const userMsg = input.trim();
    setInput("");
    setMessages(m => [...m, { role: "user", text: userMsg }]);
    setChatLoading(true);
    const res = await fetch(`${API}/chat`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ question: userMsg, window: windowMins }),
    });
    const reader = res.body.getReader();
    const decoder = new TextDecoder();
    let full = "";
    setMessages(m => [...m, { role: "assistant", text: "" }]);
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      full += decoder.decode(value);
      setMessages(m => { const c = [...m]; c[c.length - 1] = { role: "assistant", text: full }; return c; });
    }
    setChatLoading(false);
  };

  useEffect(() => { if (loaded) fetchData(); }, [windowMins]);
  useEffect(() => {
    if (!tailing) return;
    const i = setInterval(fetchData, 10000);
    return () => clearInterval(i);
  }, [tailing, windowMins]);
  useEffect(() => { if (chatRef.current) chatRef.current.scrollTop = chatRef.current.scrollHeight; }, [messages]);
  useEffect(() => () => { if (esRef.current) esRef.current.close(); }, []);

  const tooltipStyle = { contentStyle: { background: "#0a0a0f", border: "1px solid #222", borderRadius: 4, fontFamily: "monospace", fontSize: 11 } };

  const localAnomalies = anomalies.filter(a => a.local === true);
  const externalAnomalies = anomalies.filter(a => a.local === false);
  const otherAnomalies = anomalies.filter(a => a.local === null || a.local === undefined);

  return (
    <><style>{globalStyle}</style>
    <div style={{ height: "100vh", background: "#0a0a0f", color: "#e0e0e0", fontFamily: "'JetBrains Mono','Fira Code',monospace", display: "flex", flexDirection: "column" }}>

      {/* Header */}
      <div style={{ borderBottom: "1px solid #1a1a2e", padding: "14px 32px", display: "flex", alignItems: "center", justifyContent: "space-between", background: "rgba(255,255,255,0.02)", flexShrink: 0 }}>
        <div style={{ display: "flex", alignItems: "center", gap: 12 }}>
          <div style={{ width: 10, height: 10, borderRadius: "50%", background: tailing ? "#00ff87" : loaded ? "#ffb347" : "#ff3e3e", boxShadow: `0 0 8px ${tailing ? "#00ff87" : loaded ? "#ffb347" : "#ff3e3e"}`, animation: tailing ? "pulse 1.5s infinite" : "none" }} />
          <style>{`@keyframes pulse{0%,100%{opacity:1}50%{opacity:0.3}}`}</style>
          <span style={{ fontSize: 17, fontWeight: 700, letterSpacing: 2, color: "#fff" }}>NGINX ANOMALY DETECTOR</span>
          <span style={{ fontSize: 11, color: "#444" }}>// llama3</span>
          {tailing && <span style={{ fontSize: 11, color: "#00ff87" }}>● LIVE — {tailCount} entries</span>}
        </div>
        <div style={{ display: "flex", alignItems: "center", gap: 10 }}>
          <span style={{ fontSize: 11, color: "#555" }}>WINDOW</span>
          {[15, 30, 60, 120, 1440].map(w => (
            <button key={w} onClick={() => setWindowMins(w)} style={{ background: windowMins === w ? "#00ff87" : "transparent", color: windowMins === w ? "#000" : "#555", border: `1px solid ${windowMins === w ? "#00ff87" : "#222"}`, borderRadius: 4, padding: "4px 10px", fontSize: 11, cursor: "pointer", fontFamily: "inherit", letterSpacing: 1 }}>{w === 1440 ? "24h" : `${w}m`}</button>
          ))}
        </div>
      </div>

      {/* Body */}
      <div style={{ display: "grid", gridTemplateColumns: "1fr 380px", flex: 1, minHeight: 0, overflow: "hidden" }}>

        {/* Left panel */}
        <div style={{ overflowY: "auto", padding: 20, display: "flex", flexDirection: "column", gap: 16 }}>

          {/* Controls */}
          <div style={{ background: "#0d0d17", border: "1px solid #1a1a2e", borderRadius: 8, padding: 16, display: "flex", gap: 10, alignItems: "center", flexWrap: "wrap" }}>
            <input value={logPath} onChange={e => setLogPath(e.target.value)} style={{ flex: 1, minWidth: 280, background: "#07070f", border: "1px solid #222", borderRadius: 4, padding: "7px 12px", color: "#00ff87", fontFamily: "inherit", fontSize: 12 }} />
            {!tailing
              ? <button onClick={startTail} disabled={loading} style={{ background: "#00ff87", color: "#000", border: "none", borderRadius: 4, padding: "7px 18px", fontFamily: "inherit", fontWeight: 700, fontSize: 12, cursor: "pointer" }}>{loading ? "CONNECTING..." : "▶ LIVE TAIL"}</button>
              : <button onClick={stopTail} style={{ background: "#ff3e3e", color: "#fff", border: "none", borderRadius: 4, padding: "7px 18px", fontFamily: "inherit", fontWeight: 700, fontSize: 12, cursor: "pointer" }}>■ STOP</button>
            }
            <button onClick={loadFromPath} disabled={loading} style={{ background: "transparent", color: "#555", border: "1px solid #222", borderRadius: 4, padding: "7px 18px", fontFamily: "inherit", fontSize: 12, cursor: "pointer" }}>{loading ? "..." : "LOAD FILE"}</button>
            <label style={{ background: "transparent", color: "#555", border: "1px solid #222", borderRadius: 4, padding: "7px 18px", fontFamily: "inherit", fontSize: 12, cursor: "pointer" }}>
              {uploadName || "UPLOAD"}
              <input type="file" accept=".log,.txt" onChange={uploadFile} style={{ display: "none" }} />
            </label>
          </div>

          {summary && !summary.error && <>

            {/* Stats row — now includes local/external split */}
            <div style={{ display: "grid", gridTemplateColumns: "repeat(6, 1fr)", gap: 10 }}>
              {[
                { label: "TOTAL", value: summary.total, color: "#fff" },
                { label: "LOCAL IPs", value: summary.local_ip_count, color: "#00ff87", sub: `${summary.local_requests} reqs` },
                { label: "EXTERNAL IPs", value: summary.external_ip_count, color: "#ff6b6b", sub: `${summary.external_requests} reqs` },
                { label: "ERROR RATE", value: `${(Object.entries(summary.status_counts).filter(([k]) => k.startsWith("4") || k.startsWith("5")).reduce((a, [, v]) => a + v, 0) / summary.total * 100).toFixed(1)}%`, color: "#ffb347" },
                { label: "ANOMALIES", value: anomalies.length, color: anomalies.length > 0 ? "#ff3e3e" : "#00ff87" },
                { label: "UNIQUE IPs", value: summary.top_ips.length, color: "#60efff" },
              ].map(s => (
                <div key={s.label} style={{ background: "#0d0d17", border: "1px solid #1a1a2e", borderRadius: 8, padding: 14 }}>
                  <div style={{ fontSize: 9, color: "#444", letterSpacing: 2, marginBottom: 6 }}>{s.label}</div>
                  <div style={{ fontSize: 22, fontWeight: 700, color: s.color }}>{s.value}</div>
                  {s.sub && <div style={{ fontSize: 10, color: "#555", marginTop: 4 }}>{s.sub}</div>}
                </div>
              ))}
            </div>

            {/* Local vs External bar */}
            {summary.total > 0 && (
              <div style={{ background: "#0d0d17", border: "1px solid #1a1a2e", borderRadius: 8, padding: 16 }}>
                <div style={{ fontSize: 11, color: "#444", letterSpacing: 2, marginBottom: 12 }}>LOCAL vs EXTERNAL TRAFFIC</div>
                <div style={{ display: "flex", gap: 0, borderRadius: 4, overflow: "hidden", height: 28 }}>
                  <div style={{ width: `${(summary.local_requests / summary.total * 100).toFixed(1)}%`, background: "#00ff8733", borderRight: "2px solid #00ff87", display: "flex", alignItems: "center", justifyContent: "center", fontSize: 11, color: "#00ff87", fontWeight: 700, transition: "width 0.5s" }}>
                    {summary.local_requests > 0 && `${(summary.local_requests / summary.total * 100).toFixed(1)}%`}
                  </div>
                  <div style={{ flex: 1, background: "#ff3e3e22", display: "flex", alignItems: "center", justifyContent: "center", fontSize: 11, color: "#ff6b6b", fontWeight: 700 }}>
                    {summary.external_requests > 0 && `${(summary.external_requests / summary.total * 100).toFixed(1)}%`}
                  </div>
                </div>
                <div style={{ display: "flex", justifyContent: "space-between", marginTop: 8, fontSize: 11, color: "#555" }}>
                  <span style={{ color: "#00ff87" }}>● LOCAL — {summary.local_requests.toLocaleString()} requests from {summary.local_ip_count} IPs</span>
                  <span style={{ color: "#ff6b6b" }}>EXTERNAL — {summary.external_requests.toLocaleString()} requests from {summary.external_ip_count} IPs ●</span>
                </div>
              </div>
            )}

            {/* Charts */}
            {timeseries && timeseries.status_series?.length > 0 && (
              <div style={{ display: "flex", flexDirection: "column", gap: 16 }}>
                <div style={{ background: "#0d0d17", border: "1px solid #1a1a2e", borderRadius: 8, padding: 20 }}>
                  <div style={{ fontSize: 11, color: "#444", letterSpacing: 2, marginBottom: 16 }}>STATUS CODES OVER TIME</div>
                  <ResponsiveContainer width="100%" height={200}>
                    <LineChart data={timeseries.status_series}>
                      <XAxis dataKey="time" stroke="#333" tick={{ fill: "#555", fontSize: 10 }} interval="preserveStartEnd" />
                      <YAxis stroke="#333" tick={{ fill: "#555", fontSize: 10 }} />
                      <Tooltip {...tooltipStyle} />
                      <Legend wrapperStyle={{ fontSize: 11, color: "#555" }} />
                      {Object.keys(STATUS_COLORS).map(k => (
                        <Line key={k} type="monotone" dataKey={k} stroke={STATUS_COLORS[k]} strokeWidth={2} dot={false} activeDot={{ r: 4 }} connectNulls />
                      ))}
                    </LineChart>
                  </ResponsiveContainer>
                </div>

                <div style={{ background: "#0d0d17", border: "1px solid #1a1a2e", borderRadius: 8, padding: 20 }}>
                  <div style={{ fontSize: 11, color: "#444", letterSpacing: 2, marginBottom: 16 }}>TOP IPs OVER TIME</div>
                  <ResponsiveContainer width="100%" height={200}>
                    <LineChart data={timeseries.ip_series}>
                      <XAxis dataKey="time" stroke="#333" tick={{ fill: "#555", fontSize: 10 }} interval="preserveStartEnd" />
                      <YAxis stroke="#333" tick={{ fill: "#555", fontSize: 10 }} />
                      <Tooltip {...tooltipStyle} />
                      <Legend wrapperStyle={{ fontSize: 10, color: "#555" }} />
                      {(timeseries.top_ips || []).map((ip, i) => (
                        <Line key={ip} type="monotone" dataKey={ip}
                          stroke={isLocal(ip) ? IP_COLORS[i % IP_COLORS.length] : "#ff6b6b"}
                          strokeWidth={isLocal(ip) ? 2 : 2}
                          strokeDasharray={isLocal(ip) ? "0" : "4 2"}
                          dot={false} activeDot={{ r: 4 }} connectNulls
                          name={`${ip} ${isLocal(ip) ? "(local)" : "(ext)"}`}
                        />
                      ))}
                    </LineChart>
                  </ResponsiveContainer>
                  <div style={{ fontSize: 10, color: "#444", marginTop: 8 }}>
                    <span style={{ marginRight: 16 }}>— solid line = local IP</span>
                    <span style={{ borderBottom: "1px dashed #555" }}>- - dashed line = external IP</span>
                  </div>
                </div>
              </div>
            )}

            {/* Anomalies — split into local / external / server-wide */}
            <div style={{ background: "#0d0d17", border: "1px solid #1a1a2e", borderRadius: 8, padding: 20 }}>
              <div style={{ fontSize: 11, color: "#444", letterSpacing: 2, marginBottom: 16 }}>
                ANOMALIES DETECTED
                {anomalies.length > 0 && <span style={{ color: "#ff3e3e", marginLeft: 8 }}>● {anomalies.length}</span>}
              </div>

              {anomalies.length === 0 ? (
                <div style={{ color: "#00ff87", fontSize: 13 }}>✓ No anomalies detected in this window</div>
              ) : (
                <>
                  {/* Local anomalies */}
                  {localAnomalies.length > 0 && (
                    <div style={{ marginBottom: 16 }}>
                      <div style={{ fontSize: 10, color: "#00ff87", letterSpacing: 2, marginBottom: 10, display: "flex", alignItems: "center", gap: 8 }}>
                        <span style={{ width: 6, height: 6, borderRadius: "50%", background: "#00ff87", display: "inline-block" }} />
                        LOCAL MACHINE ANOMALIES ({localAnomalies.length})
                      </div>
                      {localAnomalies.map((a, i) => <AnomalyRow key={i} a={a} last={i === localAnomalies.length - 1} />)}
                    </div>
                  )}

                  {/* External anomalies */}
                  {externalAnomalies.length > 0 && (
                    <div style={{ marginBottom: 16 }}>
                      <div style={{ fontSize: 10, color: "#ff6b6b", letterSpacing: 2, marginBottom: 10, display: "flex", alignItems: "center", gap: 8 }}>
                        <span style={{ width: 6, height: 6, borderRadius: "50%", background: "#ff6b6b", display: "inline-block" }} />
                        EXTERNAL ANOMALIES ({externalAnomalies.length})
                      </div>
                      {externalAnomalies.map((a, i) => <AnomalyRow key={i} a={a} last={i === externalAnomalies.length - 1} />)}
                    </div>
                  )}

                  {/* Server-wide anomalies */}
                  {otherAnomalies.length > 0 && (
                    <div>
                      <div style={{ fontSize: 10, color: "#ffb347", letterSpacing: 2, marginBottom: 10, display: "flex", alignItems: "center", gap: 8 }}>
                        <span style={{ width: 6, height: 6, borderRadius: "50%", background: "#ffb347", display: "inline-block" }} />
                        SERVER-WIDE ({otherAnomalies.length})
                      </div>
                      {otherAnomalies.map((a, i) => <AnomalyRow key={i} a={a} last={i === otherAnomalies.length - 1} />)}
                    </div>
                  )}
                </>
              )}
            </div>

            {/* Top IPs table with local/external column */}
            {summary.top_ips_detail && (
              <div style={{ background: "#0d0d17", border: "1px solid #1a1a2e", borderRadius: 8, padding: 20 }}>
                <div style={{ fontSize: 11, color: "#444", letterSpacing: 2, marginBottom: 16 }}>TOP IPs — LOCAL vs EXTERNAL</div>
                <table style={{ width: "100%", borderCollapse: "collapse", fontSize: 12 }}>
                  <thead>
                    <tr style={{ color: "#444", fontSize: 10, letterSpacing: 1 }}>
                      <th style={{ textAlign: "left", paddingBottom: 8 }}>IP ADDRESS</th>
                      <th style={{ textAlign: "left", paddingBottom: 8 }}>TYPE</th>
                      <th style={{ textAlign: "right", paddingBottom: 8 }}>REQUESTS</th>
                      <th style={{ textAlign: "right", paddingBottom: 8 }}>SHARE</th>
                    </tr>
                  </thead>
                  <tbody>
                    {summary.top_ips_detail.map((row, i) => (
                      <tr key={i} style={{ borderTop: "1px solid #111" }}>
                        <td style={{ padding: "8px 0", color: "#ccc" }}>{row.ip}</td>
                        <td style={{ padding: "8px 0" }}><LocalBadge ip={row.ip} small /></td>
                        <td style={{ padding: "8px 0", textAlign: "right", color: "#60efff" }}>{row.count.toLocaleString()}</td>
                        <td style={{ padding: "8px 0", textAlign: "right", color: "#555" }}>{(row.count / summary.total * 100).toFixed(1)}%</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}

          </>}

          {!loaded && (
            <div style={{ flex: 1, display: "flex", alignItems: "center", justifyContent: "center", color: "#222", fontSize: 13, letterSpacing: 2, flexDirection: "column", gap: 8 }}>
              <div style={{ fontSize: 40 }}>⬡</div>
              <div>CLICK ▶ LIVE TAIL TO BEGIN</div>
            </div>
          )}
        </div>

        {/* Chat panel */}
        <div style={{ borderLeft: "1px solid #1a1a2e", display: "flex", flexDirection: "column", background: "#08080f", height: "100%", overflow: "hidden" }}>
          <div style={{ padding: "16px 20px", borderBottom: "1px solid #1a1a2e", fontSize: 11, color: "#444", letterSpacing: 2, flexShrink: 0 }}>
            ASK LLAMA3 // LOG ANALYST
          </div>
          <div ref={chatRef} style={{ flex: 1, overflowY: "auto", padding: 16, display: "flex", flexDirection: "column", gap: 12, minHeight: 0 }}>
            {messages.length === 0 && (
              <div>
                {["Which IP has the most errors?", "Are there any external attackers?", "Which local machines are misbehaving?", "Summarise the anomalies"].map(q => (
                  <div key={q} onClick={() => setInput(q)} style={{ padding: "8px 12px", border: "1px solid #1a1a2e", borderRadius: 4, marginBottom: 8, cursor: "pointer", color: "#333", fontSize: 11 }}>→ {q}</div>
                ))}
              </div>
            )}
            {messages.map((m, i) => (
              <div key={i} style={{ alignSelf: m.role === "user" ? "flex-end" : "flex-start", maxWidth: "90%", background: m.role === "user" ? "#0d2a1a" : "#0d0d17", border: `1px solid ${m.role === "user" ? "#00ff8744" : "#1a1a2e"}`, borderRadius: 8, padding: "10px 14px", fontSize: 12, lineHeight: 1.6, color: m.role === "user" ? "#00ff87" : "#ccc", whiteSpace: "pre-wrap" }}>
                {m.text}{chatLoading && i === messages.length - 1 && m.role === "assistant" && <span style={{ opacity: 0.5 }}>▋</span>}
              </div>
            ))}
          </div>
          <div style={{ padding: 16, borderTop: "1px solid #1a1a2e", display: "flex", gap: 8, flexShrink: 0 }}>
            <input value={input} onChange={e => setInput(e.target.value)} onKeyDown={e => e.key === "Enter" && !chatLoading && sendChat()} placeholder="Ask about your logs..." disabled={!loaded || chatLoading}
              style={{ flex: 1, background: "#07070f", border: "1px solid #1a1a2e", borderRadius: 4, padding: "8px 12px", color: "#e0e0e0", fontFamily: "inherit", fontSize: 12 }} />
            <button onClick={sendChat} disabled={!loaded || chatLoading || !input.trim()} style={{ background: loaded ? "#00ff87" : "#111", color: "#000", border: "none", borderRadius: 4, padding: "8px 16px", fontFamily: "inherit", fontWeight: 700, fontSize: 12, cursor: loaded ? "pointer" : "not-allowed" }}>→</button>
          </div>
        </div>
      </div>
    </div>
    </>
  );
}

function AnomalyRow({ a, last }) {
  return (
    <div style={{ display: "flex", alignItems: "flex-start", gap: 12, padding: "10px 0", borderBottom: last ? "none" : "1px solid #111" }}>
      <div style={{ width: 7, height: 7, borderRadius: "50%", background: SEVERITY_COLORS[a.severity] || "#888", boxShadow: `0 0 5px ${SEVERITY_COLORS[a.severity] || "#888"}`, marginTop: 4, flexShrink: 0 }} />
      <div style={{ flex: 1 }}>
        <div style={{ display: "flex", gap: 6, alignItems: "center", marginBottom: 4, flexWrap: "wrap" }}>
          <span style={{ fontSize: 11, color: "#fff", letterSpacing: 1 }}>{a.type.replace(/_/g, " ").toUpperCase()}</span>
          <span style={{ fontSize: 10, color: SEVERITY_COLORS[a.severity], border: `1px solid ${SEVERITY_COLORS[a.severity]}`, borderRadius: 3, padding: "1px 5px" }}>{a.severity}</span>
          {a.local !== null && a.local !== undefined && <LocalBadge ip={a.ip} small />}
        </div>
        <div style={{ fontSize: 12, color: "#60efff" }}>{a.ip}</div>
        <div style={{ fontSize: 11, color: "#555", marginTop: 2 }}>{a.detail}</div>
      </div>
    </div>
  );
}
