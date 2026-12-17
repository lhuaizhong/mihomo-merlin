<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta http-equiv="X-UA-Compatible" content="IE=Edge">
<title>Mihomo Merlin</title>
<link rel="stylesheet" type="text/css" href="index_style.css">
<link rel="stylesheet" type="text/css" href="form_style.css">
<link rel="stylesheet" type="text/css" href="/res/softcenter.css">
<script src="/js/jquery.js"></script>
<script src="/res/softcenter.js"></script>
<style>
body{font-family:Arial,"Microsoft YaHei",sans-serif;color:#333}
.mm-wrap{max-width:980px;margin:20px auto;padding:0 14px}
.mm-card{background:#fff;border:1px solid #d8d8d8;border-radius:6px;margin:12px 0;padding:18px;box-shadow:0 1px 3px rgba(0,0,0,.08)}
.mm-title{font-size:22px;font-weight:bold;margin:0 0 8px;color:#1d4f91}
.mm-subtitle{font-size:15px;color:#666;line-height:1.6}
.mm-row{display:flex;align-items:center;gap:12px;margin:12px 0}
.mm-row label{width:155px;font-weight:bold}
.mm-row input[type=text]{flex:1;min-width:0;padding:8px;border:1px solid #bbb;border-radius:4px}
.mm-row input[type=number]{width:100px;padding:7px;border:1px solid #bbb;border-radius:4px}
.mm-btn{display:inline-block;border:0;border-radius:4px;padding:8px 16px;margin:3px;background:#2f75b5;color:#fff;cursor:pointer}
.mm-btn.gray{background:#777}.mm-btn.red{background:#bb3b3b}.mm-btn.green{background:#25834a}
.mm-status{padding:10px;background:#f4f7fb;border-radius:4px;line-height:1.8;white-space:pre-wrap}
.mm-warn{color:#9a5c00;background:#fff5dc;padding:10px;border-radius:4px;line-height:1.6}
.mm-code{font-family:monospace;word-break:break-all}
.mm-small{font-size:12px;color:#777}
a.mm-btn{text-decoration:none!important;color:#fff!important;float:right}
.acl-grid{display:grid;grid-template-columns:minmax(120px,2fr) minmax(110px,1fr) 72px;gap:10px;align-items:center;padding:8px 0;border-bottom:1px solid #e0e6ec}
.acl-grid input,.acl-grid select,#proxy_group{box-sizing:border-box;width:100%;padding:8px;border:1px solid #a9b8c7;border-radius:4px;background:white;color:#223548}
.acl-grid .mm-btn{margin:0;padding:8px 6px}
.acl-grid strong{color:#425c72}
#acl_error{color:#ac2828}
#acl_help{line-height:1.7;margin-top:10px}
@media(max-width:500px){.mm-wrap{padding:0}.mm-card{padding:10px}.acl-grid{gap:5px;grid-template-columns:1fr 100px 48px}}
</style>
</head>
<body>
<div class="mm-wrap">
  <div class="mm-card">
    <a class="mm-btn gray" href="/Module_Softcenter.asp#/">← 返回软件中心</a>
    <div class="mm-title">Mihomo Merlin</div>
    <div class="mm-subtitle">面向 RAX50 梅林 ARMv7 固件的 Mihomo 内核插件。它会保留完整 YAML，包含 proxy-providers、rule-providers、地区分组和 DNS 设置。</div>
  </div>

  <div class="mm-card">
    <div class="mm-row">
      <label>订阅或配置地址</label>
      <input id="sub_url" type="text" placeholder="https://...">
    </div>
    <div class="mm-small">请粘贴完整 Mihomo/Clash YAML 地址。插件会把原文件保存到 /koolshare/mihomomerlin/config.raw.yaml，并在启动前做 Mihomo 校验。</div>
    <div style="margin-top:12px">
      <button class="mm-btn" onclick="saveConfig()">保存设置</button>
      <button class="mm-btn green" onclick="downloadConfig()">更新订阅</button>
      <button class="mm-btn gray" onclick="openLog()">插件日志</button>
      <button class="mm-btn gray" onclick="window.open('/_temp/mihomomerlin_core.log','_blank')">内核日志</button>
    </div>
  </div>

  <div class="mm-card">
    <div class="mm-row"><label>混合代理端口</label><input id="mixed_port" type="number" min="1" max="65535"></div>
    <div class="mm-row"><label>透明 TCP 端口</label><input id="redir_port" type="number" min="1" max="65535"></div>
    <div class="mm-row"><label>DNS 监听端口</label><input id="dns_port" type="number" min="1" max="65535"></div>
    <div class="mm-row"><label>管理面板端口</label><input id="api_port" type="number" min="1" max="65535"></div>
    <div class="mm-row"><label>透明代理选项</label><div>
      <label style="width:auto;font-weight:normal"><input id="udp" type="checkbox"> 启用 UDP TPROXY</label>
      <label style="width:auto;font-weight:normal;margin-left:18px"><input id="tun" type="checkbox"> 保留订阅中的 TUN</label>
    </div></div>
    <div class="mm-warn">RAX50 的 4.1 内核默认使用 TCP/DNS 透明代理。当前订阅包含 tun 段，默认会移除它，避免 auto-redirect 与路由器现有 iptables 冲突。只有在确认内核 TUN 和路由策略可用后再勾选保留 TUN。</div>
  </div>

  <div class="mm-card">
    <div class="mm-title">IP 访问控制</div>
    <div class="acl-grid"><strong>主机 IPv4 地址</strong><strong>访问策略</strong><strong>操作</strong></div>
    <div id="acl_rows"></div>
    <div class="acl-grid">
      <input id="acl_ip" aria-label="新增主机 IPv4" placeholder="192.168.10.100" maxlength="15">
      <select id="acl_mode" aria-label="新增访问策略"><option value="direct">不通过代理</option><option value="proxy">强制代理</option></select>
      <button class="mm-btn" onclick="addRule()">添加</button>
    </div>
    <div class="acl-grid"><span>其他主机</span><span>按订阅分流</span></div>
    <div class="mm-row"><label for="proxy_group">强制代理使用的组</label><input type="text" id="proxy_group" value="自动选择" maxlength="80"></div>
    <div id="acl_error" role="alert"></div>
    <div id="acl_help" class="mm-small">填写订阅中只含代理节点的组名。规则适用于插件接管的 IPv4 TCP 和已开启的 UDP 透明代理。直连设备也绕过 DNS 接管。修改后点击下方“重启并应用配置”生效。</div>
  </div>

  <div class="mm-card">
    <button class="mm-btn green" onclick="startCore()">启动</button>
    <button class="mm-btn red" onclick="stopCore()">停止</button>
    <button class="mm-btn" onclick="restartCore()">重启并应用配置</button>
    <button class="mm-btn gray" onclick="probeStatus()">刷新状态</button>
    <button class="mm-btn" onclick="openDashboard()">打开 Mihomo 面板</button>
    <div id="status" class="mm-status" style="margin-top:12px">正在读取状态...</div>
    <div class="mm-small" style="margin-top:8px">API 密钥 <span id="api_secret" class="mm-code"></span></div>
  </div>

  <div class="mm-card mm-small">
    <b>节点列表为空时的排查顺序</b>
    <ol>
      <li>先点“更新订阅”，确认校验通过。内存不足时会短暂停止代理，校验后自动恢复原服务。</li>
      <li>再点“重启并应用配置”，等待 10 到 30 秒让 proxy-providers 下载节点。</li>
      <li>打开 Mihomo 面板，在 Proxies 页面查看 provider。配置文件中的 include-all 和地区过滤器会由 Mihomo 原样处理。</li>
      <li>如果 provider URL 在路由器上无法访问，请先用可用的代理或 DNS，或者把 provider 地址换成可直连的地址。</li>
    </ol>
  </div>
</div>
<script>
var mm = {};
function byId(id){return document.getElementById(id)}
var pollTimer;
var taskSince=0;
function probeStatus(){
  clearTimeout(pollTimer);
  api('probe',{},refreshStatus);
}
function randomId(){return 1+Math.floor(Math.random()*99999999)}
function busy(active){
  $('button').filter(function(){return /^(保存设置|更新订阅|启动|停止|重启并应用配置)$/.test(this.textContent)}).prop('disabled',active);
}
function api(action, fields, done){
  if(!fields)return;
  var body={id:randomId(),method:'mihomomerlin_config.sh',params:[action],fields:fields||{}};
  busy(true);
  if(action!=='probe')byId('status').textContent='正在提交操作…';
  $.ajax({type:'POST',url:'/_api/',data:JSON.stringify(body),dataType:'json',timeout:15000,
    success:function(r){
      if(String(r.result)!==String(body.id)){
        busy(false);
        byId('status').textContent='操作未受理，请刷新状态后重试。';
        return;
      }
      done();
    },
    error:function(){if(action==='probe'){refreshStatus();return}busy(false);byId('status').textContent='未收到路由器响应，请刷新状态并查看插件日志。'}
  });
}
function ruleError(message){
  byId('acl_error').textContent=message;
  byId('acl_error').scrollIntoView({block:'nearest'});
  return null;
}
function readRules(){
  byId('acl_error').textContent='';
  var rows=byId('acl_rows').children, rules=[], seen={};
  for(var i=0;i<=rows.length;i++){
    var row=rows[i];
    var ip=(row?row.querySelector('input'):byId('acl_ip')).value.trim();
    if(!row&&!ip)break;
    if(!/^(?:\d{1,3}\.){3}\d{1,3}$/.test(ip)||ip.split('.').some(function(n){return +n>255||String(+n)!==n})){
      return ruleError('请输入有效的 IPv4 地址。');
    }
    if(seen[ip])return ruleError('同一个 IP 只能设置一条规则。');
    seen[ip]=true;
    rules.push(ip+':'+(row?row.querySelector('select'):byId('acl_mode')).value);
  }
  return rules;
}
function renderRules(rules){
  var list=byId('acl_rows');
  list.textContent='';
  rules.forEach(function(entry){
    if(!entry)return;
    var parts=entry.split(':'), row=document.createElement('div');
    row.className='acl-grid';
    var input=byId('acl_ip').cloneNode(false), mode=byId('acl_mode').cloneNode(true);
    input.removeAttribute('id');
    mode.removeAttribute('id');
    input.setAttribute('aria-label','主机 IPv4');
    mode.setAttribute('aria-label','访问策略');
    input.value=parts[0];
    mode.value=parts[1];
    var remove=document.createElement('button');
    remove.className='mm-btn red';
    remove.textContent='删除';
    remove.onclick=function(){list.removeChild(row);byId('acl_error').textContent=''};
    row.appendChild(input);
    row.appendChild(mode);
    row.appendChild(remove);
    list.appendChild(row);
  });
  byId('acl_ip').value='';
}
function addRule(){
  if(!byId('acl_ip').value.trim())return ruleError('请填写要添加的主机 IP。');
  var rules=readRules();
  if(rules)renderRules(rules);
}
function getFields(){
  var rules=readRules(), group=byId('proxy_group').value.trim();
  if(!rules)return null;
  if(!group||/[,":#{}\\\x00-\x1f]/.test(group)||/^(DIRECT|REJECT|PASS|COMPATIBLE)$/i.test(group)){
    return ruleError('请填写有效的代理组名称。');
  }
  return {
    mihomomerlin_acl:rules.join(','),
    mihomomerlin_proxy_group:group,
    mihomomerlin_sub_url:byId('sub_url').value,
    mihomomerlin_mixed_port:byId('mixed_port').value,
    mihomomerlin_redir_port:byId('redir_port').value,
    mihomomerlin_dns_port:byId('dns_port').value,
    mihomomerlin_api_port:byId('api_port').value,
    mihomomerlin_udp:byId('udp').checked?'1':'0',
    mihomomerlin_tun:byId('tun').checked?'1':'0'
  };
}
function applyFields(){
  renderRules((mm.mihomomerlin_acl||'').split(','));
  byId('proxy_group').value=mm.mihomomerlin_proxy_group||'自动选择';
  byId('sub_url').value=mm.mihomomerlin_sub_url||'';
  byId('mixed_port').value=mm.mihomomerlin_mixed_port||'7890';
  byId('redir_port').value=mm.mihomomerlin_redir_port||'7891';
  byId('dns_port').value=mm.mihomomerlin_dns_port||'1053';
  byId('api_port').value=mm.mihomomerlin_api_port||'9090';
  byId('udp').checked=mm.mihomomerlin_udp==='1';
  byId('tun').checked=mm.mihomomerlin_tun==='1';
  byId('api_secret').textContent=mm.mihomomerlin_api_secret||'';
  clearTimeout(pollTimer);
  var task=mm.mihomomerlin_task;
  busy(!!task);
  if(task){
    byId('status').textContent=({start:'正在启动',restart:'正在重启',download:'正在下载并校验订阅',stop:'正在停止'}[task]||'处理中')+'…';
    if(!taskSince)taskSince=Date.now();
    if(Date.now()-taskSince>30000){
      byId('status').textContent+=' 任务尚未结束，可刷新状态或重试停止。';
      $('button').filter(function(){return this.textContent==='停止'}).prop('disabled',false);
    }
    pollTimer=setTimeout(Date.now()-taskSince>12000?probeStatus:refreshStatus,3000);
    return;
  }
  taskSince=0;
  var state=mm.mihomomerlin_state||'stopped';
  byId('status').textContent='状态: '+state+'\n内核: '+(mm.mihomomerlin_core_version||'未知')+'\nPID: '+(mm.mihomomerlin_pid||'-')+'\n配置更新时间: '+(mm.mihomomerlin_config_mtime||'-')+'\n最近日志: '+(mm.mihomomerlin_last_log||'-')+'\n错误: '+(mm.mihomomerlin_last_error||'-');
}
function refreshStatus(){
  $.ajax({type:'GET',url:'/_api/mihomomerlin',cache:false,dataType:'json',success:function(r){mm=(r&&r.result&&r.result[0])||{};applyFields()},error:function(){busy(true);byId('status').textContent='无法读取软件中心 API，请刷新状态'}})
}
function saveConfig(){api('status',getFields(),function(){refreshStatus();alert('设置已保存')})}
function downloadConfig(){api('download',getFields(),refreshStatus)}
function startCore(){api('start',getFields(),function(){refreshStatus()})}
function stopCore(){api('stop',{},function(){refreshStatus()})}
function restartCore(){api('restart',getFields(),function(){refreshStatus()})}
function openLog(){window.open('/_temp/mihomomerlin.log','_blank')}
function openDashboard(){window.open(location.protocol+'//'+location.hostname+':'+(byId('api_port').value||'9090')+'/ui/','_blank')}
$(function(){busy(true);probeStatus()})
</script>
</body>
</html>
