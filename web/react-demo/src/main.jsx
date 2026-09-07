import React, { useState } from 'react';
import { createRoot } from 'react-dom/client';
import './style.css';

function App() {
  // The counter exercises React state without requesting any remote assets.
  const [count, setCount] = useState(0);
  return <main>
    <p className="eyebrow">FREE DESKTOP / REACT</p>
    <h1>从这里开始创作。</h1>
    <p>React 和 Vite 已安装在当前项目中，可以离线编辑和运行。</p>
    <button onClick={() => setCount(value => value + 1)}>已点击 {count} 次</button>
    <p className="hint">编辑 src/main.jsx，页面会自动更新。</p>
  </main>;
}

createRoot(document.getElementById('root')).render(<App />);
