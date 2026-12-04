module.exports =
  pkg:
    name: 'pie', version: '0.0.1'
    # lite: 不帶 d3 的 base. 補間改用 chart.anim, 可以逐格錄影 ( 見 @plotdb/chart utils/anim )
    extend: {name: "@makechart/base", version: "^0.2.2", path: "lite/index.html"}
    dependencies: []
    i18n:
      "zh-TW":
        value: "數值"
        name: "名稱"
        category: "分類"
        other: "其它"
  init: ({root, context, pubsub, t}) ->
    pubsub.fire \init, mod: mod {context, t}

mod = ({context, t}) ->
  {chart} = context
  {format, shape, anim: {join}} = chart.utils
  svgns = "http://www.w3.org/2000/svg"
  sample: ->
    raw: [1 to 30].map (val) ~>
      {
        val: (10 * Math.random!).toFixed(2)
        c1: "A#{Math.ceil(Math.random! * 7)}"
        c2: "B#{Math.ceil(Math.random! * 4)}"
        c3: "C#{Math.ceil(Math.random! * 4)}"
        name: "N:#{val}"
      }
    binding:
      name: {key: \name}
      category: [{key: \c1}, {key: \c2}, {key: \c3}]
      value: {key: \val}
  # 樣式預設集: 編輯器套用時先重設為預設值再深度合併 config ( palette 與 background 保留 ),
  # 所以 config 只寫跟預設不同的部分. pie 可調的外觀只有 donut 與 legend, 樣式就從這兩組做變化
  styles:
    * id: \default, name: {en: "Default", "zh-TW": "預設"}, config: {}
    * id: \pie, name: {en: "Pie", "zh-TW": "實心圓餅"}
      config: donut: {percent: 0, padding: 0}
    * id: \ring, name: {en: "Thin ring", "zh-TW": "細環"}
      config: donut: {percent: 0.86, padding: 0}
    # padding 也決定扇形之間的縫 ( padAngle ), 加大就成為分離的扇形
    * id: \gaps, name: {en: "Separated wedges", "zh-TW": "扇形間隔"}
      config: donut: {percent: 0.45, padding: 0.4}
    * id: \bottom, name: {en: "Legend below", "zh-TW": "圖例在下"}
      config:
        donut: {percent: 0.32}
        legend: {position: \bottom}
    # 不要圖例, 圓環放到最大, 扇形之間留細縫
    * id: \minimal, name: {en: "Minimal", "zh-TW": "極簡"}
      config:
        donut: {percent: 0.6, padding: 0.1}
        legend: {enabled: false}
  config: chart.utils.config.from({
    tip: \tip
    preset: \default
    legend: \legend
  }) <<<
    donut:
      percent: type: \number, default: 0.7, min: 0, max: 1, step: 0.01, desc: {en: "size of the hole in the middle, as a share of the radius ( 0 to 1 ); 0 makes a full pie", "zh-TW": "中間空心的大小，佔半徑的比例 ( 0 到 1 )；0 為實心圓餅"}
      padding: type: \number, default: 0.03, min: 0, max: 1, step: 0.01, desc: {en: "share of the ring band left as gaps between the nested category rings ( 0 to 1 ); larger also widens the gaps between wedges", "zh-TW": "多層分類圓環之間的空隙，佔環帶寬度的比例 ( 0 到 1 )；越大扇形之間的縫也越寬"}
  # 段落 ( tab ) 的說明, key 是段落的路徑. preset 的段落由 chart.utils.config.tabinfo 掛上來, 共用的 common 由核心補
  tabinfo: chart.utils.config.tabinfo({tip: \tip, legend: \legend}) <<<
    donut: desc: {en: "the hole in the middle and the gaps between the category rings", "zh-TW": "中間的空心，以及各層分類圓環之間的空隙"}
  dimension:
    name: {type: \NCO, name: "name", priority: 10}
    value: {type: \R, name: "value", priority: 20}
    category: {type: \C, name: "category", priority: 25, multiple: true}
  init: ->
    @g = Object.fromEntries <[view legend]>.map ~>
      [it, @layout.get-group(it).appendChild(document.createElementNS svgns, \g)]
    @tint = tint = new chart.utils.tint!
    @tip = new chart.utils.tip {
      root: @root
      accessor: ({evt}) ~>
        if !(evt.target and d = evt.target.__data__) => return null
        v = if isNaN(d.value) => '-'
        else "#{format.from(@cfg.tip.format or '.2s')(d.value)}#{@binding.value.unit or ''}"
        return {name: d.name or (if d.category => d.category[* - 1] else '-'), value: v}
      range: ~> @layout.get-node \view .getBoundingClientRect!
    }
    @legend = new chart.utils.legend do
      layout: @layout
      name: 'legend'
      root: @root
      shape: (d) -> @setAttribute \fill, tint.get d.text
      cfg: selectable: true
    @legend.on \select, ~>
      # legend.crossfilter 打開時, legend 與 wedge 點選共用同一份選取 -
      # 走 filter 這條路, 連動就會跟 wedge 點選完全一樣 ( 也不會有兩套狀態打架 )
      if (@cfg.legend or {}).crossfilter =>
        return @local.legend-to-filter!
      @parse!; @bind!; @resize!; @render!
    @arc = shape.arc!
      .startAngle 0
      .endAngle(Math.PI / 2)
    @total = {}
    @hover = {}

  destroy: -> @tip.destroy!

  # 宣告這張圖自己會發 filter. host ( 例如 dashboard ) 據此決定要不要再拿 select 事件代打.
  # chart.filter 已經幫我們 parse / bind / resize / render, 這裡只要不擋著就好.
  filter: (filters, internal) ->
    if !((@cfg.legend or {}).crossfilter) => return
    @local.filter-to-legend!

  # 點 wedge 一律發 filter; 點圖例只有 legend.crossfilter 時才發 ( 否則只是顯示 / 隱藏 ). 兩者都寫 name
  interactions: ->
    if (@cfg.legend or {}).crossfilter => {click: <[name]>, legend: <[name]>} else {click: <[name]>}


  parse: ->
    @tint.reset!
    bind-cat = @binding.category or []
    oall = @all
    @all = all = []
    # subval: 這一筆有多少被選中 ( 由核心的 subset 通道掛上來 ). 往上聚合時一起加,
    # 這樣內外圈的比例都對得起來
    data = @data.map -> {} <<< it <<< {
      value: (if isNaN(+it.value) or !it.value => 0 else +it.value)
      subval: (if !it.subset => null else (if isNaN(+it.subset.value) => 0 else +it.subset.value))
    }
    for i from 0 til bind-cat.length =>
      hash = {}
      data.map ~>
        cat = it.category.slice 0, i + 1
        key = cat.map(-> "#{(it or '')}".replace(/\//g,'//')).join('/')
        if !hash[key] => hash[key] = {category: cat, color-key: cat.0 or it.name, value: 0, subval: null}
        hash[key].value += it.value
        if it.subval? => hash[key].subval = (hash[key].subval or 0) + it.subval
      all.push [v for k,v of hash]
    all.push data.map(->{color-key: it.category.0 or it.name} <<< it)

    for i from 0 til all.length =>
      list = all[i]
      list.sort (a,b) ->
        for j from 0 til i =>
          la = all[j].filter ->
            for k from 0 til j => if it.category[k] != a.category[k] => return false
            return true
          lb = all[j].filter ->
            for k from 0 til j => if it.category[k] != b.category[k] => return false
            return true
          ia = la.map(->it.category[j]).indexOf(a.category[j])
          ib = lb.map(->it.category[j]).indexOf(b.category[j])
          if ia == ib => continue
          return ia - ib
        b.value - a.value
    all.map (list,j) -> list.map (n,i) -> n._idx = i; n._lv = j
    if oall => all.map (d,i) -> d.map (e,j) ->
      if oall[i] and oall[i][j] => e <<< oall[i][j]{old, cur}
    lgdata = @all.0.map -> text: it.color-key, key: it.color-key, value: it.value
    @legend.data lgdata

  bind: ->
    # picked 決定這一片佔不佔角度 ( shrink 時關掉就整片消失 );
    # legend-dim 則是 dim 模式下「留著位置但灰掉」
    @all.map (list) ~> list.map (n) ~>
      n.picked = @legend.is-visible n.color-key
      n.legend-dim = !@legend.is-selected n.color-key

  resize: ->
    @tip.toggle(if @cfg.{}tip.enabled? => @cfg.tip.enabled else true)
    @root.querySelector('.pdl-layout').classList.toggle \legend-bottom, (@cfg.legend.position == \bottom)
    @legend.config({} <<< @cfg.legend)
    @legend.update!
    @layout.update false
    rbox = @root.getBoundingClientRect!
    lbox = @layout.get-box \legend
    if @cfg.legend.position == \bottom =>
      [w, h] = [rbox.width, rbox.height - lbox.height]
    else
      [w, h] = [rbox.width - lbox.width, rbox.height]
    size = if w > h => h else w
    @layout.get-node \view .style <<<
      width: "#{size}px", height: "#{size}px"
    @layout.update false

  render: ->
    {binding, legend, arc, tint, all, cfg, hover} = @
    render = ~> @render!
    self = @
    # 被 filter 排除的 wedge 的透明度; 與 hover 的效果相乘, 兩者互不覆蓋
    dimmed = ((cfg.common or {}).subset or {}).opacity
    dimmed = if dimmed? => dimmed else 0.2
    # partial: wedge 角度不變, 沿半徑切內外兩段 - 內段是被選中的部分, 外段灰掉.
    # 這樣單一 wedge 的選取 ( 角度 / 位置 ) 完全不受影響
    partial = (@subset.mode! == \partial) and !!@_subset
    picked-of = (d) ->
      f = ((binding.name or {}).filter or {}).value
      # f 是 [] 表示「什麼都沒選」, 跟「沒有篩選」不一樣, 所以這裡只看存不存在
      if !f => return 1
      # 類別 wedge: 底下有任一個資料點被選中就算選中, 選中的那一路從內圈亮到外圈
      if self.local.names-of(d).some(-> it in f) => 1 else dimmed
    box = @layout.get-box \view
    [w,h] = [box.width, box.height]
    size = Math.min(w,h)

    @total.old = @total.cur
    @total.cur = @all.0.reduce(((a,b) -> a + (if b.picked => b.value else 0)),0) or 1
    if !@total.old => @total.old = @total.cur

    all.map (list, j) ~>
      offset = 0

      r1 = cfg.donut.percent * size/2
      r2 = size/2
      rp = cfg.donut.padding * (r2 - r1) / ((all.length - 1) or 1)
      rd = ((r2 - r1) * (1 - cfg.donut.padding)) / (all.length or 1)
      rr1 = r1 + (rd + rp) * j
      rr2 = r1 + (rd + rp) * j + rd
      rp = 0.002 * rp

      for i from 0 til list.length =>
        obj = list[i]
        if !obj.old => obj.old = {s: (if list[i - 1] => that.old.e else 0), e: 0, es: 0, r1: rr1, r2: rr1, rp: rp}
        if obj.cur => obj.old = obj.cur
        val = (obj.value or 0)

        ratio = if !partial => 1
        else if !val => 0
        else Math.max 0, Math.min(1, (obj.subval or 0) / val)
        # es: 被選中那一段的結束位置. 跟 wedge 同一個圓心角起點, 順時鐘吃掉 ratio 的角度 -
        # 整片的角度與位置完全不動, 只有色塊吃到哪裡在變
        obj.cur =
          s: offset
          e: offset + (if obj.picked => val else 0)
          es: offset + (if obj.picked => val * ratio else 0)
          r1: rr1, r2: rr2, rp: rp
        for k in <[old cur]> =>
          o = obj[k]
          t = if k == \old => @total.old else @total.cur
          o.angle =
            s: 2 * Math.PI * o.s / t
            e: 2 * Math.PI * o.e / t
            es: 2 * Math.PI * (o.es ? o.e) / t
        if obj.picked => offset += val

    # ek: 結束角要用哪一個 - e 是整片 wedge, es 是被選中的那一段
    interpolate-arc = (a1, a2, i, ek = \e) ~> (t) ~>
      arc
        .innerRadius (a2.r1 - a1.r1) * t + a1.r1
        .outerRadius (a2.r2 - a1.r2) * t + a1.r2
        .padAngle (a2.rp - a1.rp) * t + a1.rp

      s = (a2.angle.s - a1.angle.s) * t + a1.angle.s
      [e1, e2] = [(a1.angle[ek] ? a1.angle.e), (a2.angle[ek] ? a2.angle.e)]
      e = (e2 - e1) * t + e1
      @arc.startAngle s .endAngle e
      @arc!

    # 整個色盤交給 tint ( 不只色碼 ), 色盤的 tag 才能指定類別的顏色
    if @cfg? and @cfg.palette => @tint.set @cfg.palette
    box = @layout.get-box \view
    @g.view.setAttribute \transform, "translate(#{box.width / 2},#{box.height / 2})"

    tween = (n, attrs) ~> @anim.tween n, attrs, {duration: 350}
    drop = (n) ~>
      @anim.interrupt n
      n.remove!
    color-of = (d) -> tint.get(d.color-key or d._idx)
    opacity-of = (d) ->
      # partial 時灰階本身已經表示未選中, 不再降透明
      op = if d.legend-dim => legend.opacity!
      else if partial => 1
      else picked-of d
      if !(h = hover.item) => return op
      if h.category =>
        for j from 0 til h.category.length =>
          if d.category[j] != h.category[j] => return op * 0.3
          if j == d.category.length - 1 => break
        if d._lv == h._lv and d != h => return op * 0.3
        return op
      else if hover.item.name == d.name => op else op * 0.3
    key = (d) -> d.name or d._idx

    rj = join root: @g.view, tag: \g, cls: \ring, data: @all
    rj.exit.map drop
    rj.nodes.map (ring, j) ->
      d = ring.__data__
      pj = join root: ring, tag: \path, cls: \data, data: d, key: key
      pj.exit.map drop
      pj.enter.map (n) ->
        n.addEventListener \mouseover, ->
          hover.item = n.__data__
          render!
        n.addEventListener \mouseout, ->
          hover.item = null
          render!
        # mod 自己的工具方法放在 mod.local, 核心建構時綁到實例上
        n.addEventListener \click, (e) -> self.local.toggle-select e, n.__data__
        n.setAttribute \opacity, 0
        n.setAttribute \fill, color-of(n.__data__)
      pj.nodes.map (n) ->
        d = n.__data__
        c = color-of d
        tween n, do
          d: interpolate-arc d.old, d.cur, j
          # legend 關掉的只降透明 ( 保留顏色才認得出是哪一項 ); 灰化是 partial 的手法
          fill: if partial and !d.legend-dim => self.subset.color(c) else c
          opacity: opacity-of d

      subs = if !partial => [] else d.filter -> !it.legend-dim
      sj = join root: ring, tag: \path, cls: \subset, data: subs, key: key
      sj.exit.map drop
      sj.enter.map (n) ->
        # 蓋在上面但不吃事件, 點擊 / hover 一律由底下那片 wedge 處理
        n.style.pointerEvents = \none
        n.setAttribute \opacity, 0
      sj.nodes.map (n) ->
        d = n.__data__
        tween n, do
          d: interpolate-arc d.old, d.cur, j, \es
          fill: color-of d
          opacity: 1

    legend.render!

  # 這張圖自己的工具方法. `local` 是核心保留給圖表的位置, 核心不管裡面有什麼,
  # 建構時會綁到實例上, 所以呼叫端寫 `@local.xxx()` 就好
  local:

    # filter -> legend: 讓 legend 的勾選跟著外面的篩選狀態走
    # filter 一律寫 name ( host 拿它對資料點那一欄 ). 類別 wedge 和圖例 ( key 是第一層類別 ) 都換成
    # 底下資料點的 name - 直接寫類別名稱的話, host 會拿類別的值去篩 name 那一欄, 什麼都篩不到
    names-of: (d) ->
      leaves = @all[* - 1] or []
      if !d.category or d._lv == @all.length - 1 => return if d.name? => [d.name] else []
      cat = d.category
      leaves
        .filter (n) -> [0 til cat.length].every (i) -> n.category[i] == cat[i]
        .map (.name)
        .filter (-> it?)

    # filter -> legend: 讓 legend 的勾選跟著外面的篩選狀態走. 底下有資料點被選中的那一項就勾起來
    filter-to-legend: ->
      vs = ((@binding.name or {}).filter or {}).value
      if !vs? => return @legend.select null
      leaves = (@all[* - 1] or []).filter -> it.name in vs
      @legend.select Array.from(new Set(leaves.map (.color-key)))

    # legend -> filter: legend 的勾選就是 filter 的值列表.
    # 全選 ( selected! 回 null ) = 沒有篩選; 全不選 ( 回 [] ) = 篩選出空集合, 兩者不同 -
    # 混為一談的話「全不選」按下去會彈回全選
    legend-to-filter: ->
      ks = @legend.selected!
      vs = if !ks? => null
      else (@all[* - 1] or []).filter(-> it.color-key in ks).map((.name)).filter (-> it?)
      @filter {name: (if vs? => {type: \index, value: vs} else undefined)}, true

    # wedge 的選取: 單擊只選這一個, shift 增刪, 再點一次選到只剩自己的那個就清空.
    # 類別 wedge 選的是它底下所有資料點 ( 見 names-of ).
    # 走 chart.filter 這條既有的路 ( 跟 bar 的 brush 一樣 ), 所以 host 收到的是同一種 filter 事件.
    toggle-select: (evt, d) ->
      ks = @local.names-of d
      if !ks.length => return
      vs = (((@binding.name or {}).filter or {}).value or []).slice!
      vs = if evt and evt.shiftKey =>
        if ks.every(-> it in vs) => vs.filter (-> !(it in ks)) else vs ++ ks.filter(-> !(it in vs))
      else if vs.length == ks.length and ks.every(-> it in vs) => []
      else ks
      @filter {name: (if vs.length => {type: \index, value: vs} else undefined)}, true
