<script lang="ts">
  import { onMount } from "svelte";
  import {
    Archive,
    ArrowLeft,
    Check,
    ChevronDown,
    Database,
    FileDown,
    List,
    LayoutGrid,
    Plus,
    Save,
    Search,
    Table2,
    Trash2,
  } from "@lucide/svelte";
  import {
    archiveWorkspaceDatabase,
    createWorkspaceDatabase,
    createWorkspaceDatabaseRow,
    createWorkspaceDatabaseView,
    deleteWorkspaceDatabaseRow,
    listWorkspaceDatabaseRows,
    listWorkspaceDatabaseViews,
    listWorkspaceDatabases,
    saveWorkspaceDatabase,
    saveWorkspaceDatabaseRow,
    type WorkspaceDatabase,
    type WorkspaceDatabaseRow,
    type WorkspaceDatabaseView,
  } from "$lib/workspace-database-api";
  import { evaluateWorkspaceFormula, type FormulaProperty } from "$lib/workspace-formula";

  type PropertyType = "text" | "number" | "checkbox" | "date" | "select" | "formula";
  type Property = {
    id: string;
    name: string;
    type: PropertyType;
    options?: string[];
    formula?: string;
  };
  type Schema = { properties: Property[] };
  type Values = Record<string, unknown>;
  type ViewType = "table" | "board" | "list";

  let databases: WorkspaceDatabase[] = [];
  let selectedDatabase: WorkspaceDatabase | null = null;
  let rows: WorkspaceDatabaseRow[] = [];
  let views: WorkspaceDatabaseView[] = [];
  let properties: Property[] = [];
  let activeView: ViewType = "table";
  let search = "";
  let loading = true;
  let busy = false;
  let message = "";
  let error = "";
  let newDatabaseTitle = "";
  let newPropertyName = "";
  let newPropertyType: PropertyType = "text";
  let formulaPropertyId = "";
  let formulaSource = "";
  let viewName = "";
  let pendingValues: Record<number, Values> = {};

  $: visibleRows = rows
    .map(row => ({ ...row, values: parseValues(row.valuesJson) }))
    .filter(row => {
      if (!search.trim()) return true;
      const query = search.trim().toLocaleLowerCase();
      return properties.some(property => {
        const value = property.type === "formula"
          ? formulaValue(row.values, property)
          : row.values[property.id];
        return String(value ?? "").toLocaleLowerCase().includes(query);
      });
    });
  $: formulaProperties = properties.filter(property => property.type === "formula");
  $: selectableProperties = properties.filter(property => property.type === "select");
  $: boardProperty = selectableProperties[0] ?? properties.find(property => property.type === "text");
  $: boardGroups = boardProperty ? groupRows(boardProperty) : [];
  $: formulaErrors = collectFormulaErrors();

  onMount(() => {
    void refreshDatabases();
  });

  function parseSchema(json: string): Schema {
    try {
      const value = JSON.parse(json) as Schema;
      return value && Array.isArray(value.properties) ? value : { properties: [] };
    } catch {
      return { properties: [] };
    }
  }

  function parseValues(json: string): Values {
    try {
      const value: unknown = JSON.parse(json);
      return value && typeof value === "object" && !Array.isArray(value) ? value as Values : {};
    } catch {
      return {};
    }
  }

  function defaultSchema(): Schema {
    return {
      properties: [
        { id: "name", name: "Name", type: "text" },
        { id: "status", name: "Status", type: "select", options: ["Not started", "In progress", "Done"] },
        { id: "due", name: "Due date", type: "date" },
        { id: "priority", name: "Priority", type: "number" },
        { id: "done", name: "Done", type: "checkbox" },
      ],
    };
  }

  async function refreshDatabases() {
    loading = true;
    error = "";
    try {
      databases = await listWorkspaceDatabases();
      if (selectedDatabase) {
        const latest = databases.find(item => item.id === selectedDatabase?.id);
        if (!latest) {
          selectedDatabase = null;
          rows = [];
          views = [];
          properties = [];
        } else {
          selectedDatabase = latest;
          await refreshSelectedDatabase();
        }
      }
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      loading = false;
    }
  }

  async function openDatabase(database: WorkspaceDatabase) {
    selectedDatabase = database;
    search = "";
    error = "";
    message = "";
    await refreshSelectedDatabase();
  }

  async function refreshSelectedDatabase() {
    if (!selectedDatabase) return;
    try {
      const [nextRows, nextViews] = await Promise.all([
        listWorkspaceDatabaseRows(selectedDatabase.id),
        listWorkspaceDatabaseViews(selectedDatabase.id),
      ]);
      rows = nextRows;
      views = nextViews;
      properties = parseSchema(selectedDatabase.schemaJson).properties;
      if (!views.some(view => view.viewType === activeView)) {
        activeView = (views[0]?.viewType as ViewType) || "table";
      }
      pendingValues = {};
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function makeDatabase() {
    if (!newDatabaseTitle.trim() || busy) return;
    busy = true;
    error = "";
    try {
      const id = await createWorkspaceDatabase(
        newDatabaseTitle.trim(),
        "",
        JSON.stringify(defaultSchema()),
      );
      newDatabaseTitle = "";
      await refreshDatabases();
      const database = databases.find(item => item.id === id);
      if (database) await openDatabase(database);
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  function buildSchema(): string {
    for (const property of properties) {
      if (!property.id.trim() || !property.name.trim()) {
        throw new Error("Every property needs an ID and a name.");
      }
      if (property.type === "select" && !(property.options || []).some(option => option.trim())) {
        throw new Error(property.name + " needs at least one select option.");
      }
    }
    return JSON.stringify({ properties });
  }

  async function saveSchema(): Promise<boolean> {
    if (!selectedDatabase) return false;
    busy = true;
    error = "";
    try {
      const schemaJson = buildSchema();
      await saveWorkspaceDatabase(
        selectedDatabase.id,
        selectedDatabase.title,
        selectedDatabase.description,
        schemaJson,
      );
      selectedDatabase = { ...selectedDatabase, schemaJson };
      message = "Database properties saved locally.";
      await refreshDatabases();
      return true;
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
      return false;
    } finally {
      busy = false;
    }
  }

  async function addProperty() {
    const name = newPropertyName.trim();
    if (!name || !selectedDatabase) return;
    const id = name.toLocaleLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "") || "property_" + Date.now();
    if (properties.some(property => property.id === id)) {
      error = "A property with that name already exists.";
      return;
    }
    const previousProperties = properties;
    properties = [...properties, {
      id,
      name,
      type: newPropertyType,
      ...(newPropertyType === "select" ? { options: ["Option 1", "Option 2"] } : {}),
      ...(newPropertyType === "formula" ? { formula: "1 + 1" } : {}),
    }];
    if (await saveSchema()) {
      newPropertyName = "";
    } else {
      properties = previousProperties;
    }
  }

  async function removeProperty(propertyId: string) {
    if (!selectedDatabase) return;
    const previousProperties = properties;
    properties = properties.filter(property => property.id !== propertyId);
    // Keep row values for removed properties as dormant data. This avoids
    // partially deleting user values if a row write fails mid-operation.
    if (!(await saveSchema())) properties = previousProperties;
  }

  async function addRow() {
    if (!selectedDatabase) return;
    const values: Values = {};
    for (const property of properties) {
      if (property.type === "checkbox") values[property.id] = false;
      else if (property.type === "number") values[property.id] = null;
      else if (property.type === "select") values[property.id] = property.options?.[0] ?? "";
      else values[property.id] = "";
    }
    try {
      await createWorkspaceDatabaseRow(selectedDatabase.id, JSON.stringify(values));
      await refreshSelectedDatabase();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  function setPendingValue(rowId: number, propertyId: string, value: unknown) {
    const row = rows.find(item => item.id === rowId);
    if (!row) return;
    const base = pendingValues[rowId] ?? parseValues(row.valuesJson);
    pendingValues = {
      ...pendingValues,
      [rowId]: { ...base, [propertyId]: value },
    };
  }

  async function commitRow(rowId: number) {
    const values = pendingValues[rowId];
    if (!values) return;
    try {
      await saveWorkspaceDatabaseRow(rowId, JSON.stringify(values));
      rows = rows.map(row => row.id === rowId
        ? { ...row, valuesJson: JSON.stringify(values) }
        : row);
      const next = { ...pendingValues };
      delete next[rowId];
      pendingValues = next;
      error = "";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function removeRow(rowId: number) {
    try {
      await deleteWorkspaceDatabaseRow(rowId);
      rows = rows.filter(row => row.id !== rowId);
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  function valuesForRow(row: WorkspaceDatabaseRow): Values {
    return pendingValues[row.id] ?? parseValues(row.valuesJson);
  }

  function formulaValue(values: Values, property: Property): unknown {
    try {
      return evaluateWorkspaceFormula(
        property.formula || "",
        values,
        properties as FormulaProperty[],
      );
    } catch {
      return "Formula error";
    }
  }

  function collectFormulaErrors(): string[] {
    const errors: string[] = [];
    for (const property of formulaProperties) {
      if (!property.formula?.trim()) errors.push(property.name + ": formula is empty");
      else {
        try {
          evaluateWorkspaceFormula(property.formula, {}, properties as FormulaProperty[]);
        } catch (cause) {
          errors.push(property.name + ": " + (cause instanceof Error ? cause.message : String(cause)));
        }
      }
    }
    return errors;
  }

  function groupRows(property: Property) {
    const groups = new Map<string, typeof visibleRows>();
    for (const row of visibleRows) {
      const value = String(row.values[property.id] ?? "No value");
      const group = groups.get(value) ?? [];
      group.push(row);
      groups.set(value, group);
    }
    return [...groups.entries()].map(([name, items]) => ({ name, rows: items }));
  }

  async function setView(viewType: ViewType) {
    activeView = viewType;
    if (!selectedDatabase) return;
    if (!views.some(view => view.viewType === viewType)) {
      const name = viewType[0].toUpperCase() + viewType.slice(1);
      try {
        const id = await createWorkspaceDatabaseView(selectedDatabase.id, name, viewType, "{}");
        views = [...views, {
          id, databaseId: selectedDatabase.id, name, viewType, configJson: "{}",
          createdAt: new Date().toISOString(), updatedAt: new Date().toISOString(),
        }];
      } catch (cause) {
        error = cause instanceof Error ? cause.message : String(cause);
      }
    }
  }

  async function archiveSelectedDatabase() {
    if (!selectedDatabase || !window.confirm("Archive this database?")) return;
    try {
      await archiveWorkspaceDatabase(selectedDatabase.id);
      selectedDatabase = null;
      rows = [];
      views = [];
      await refreshDatabases();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  function valueText(row: WorkspaceDatabaseRow, property: Property): string {
    const values = valuesForRow(row);
    const value = property.type === "formula"
      ? formulaValue(values, property)
      : values[property.id];
    return value === null || value === undefined ? "" : String(value);
  }

  function exportCsv() {
    const escape = (value: unknown) => '"' + String(value ?? "").replace(/"/g, '""') + '"';
    const csv = [
      properties.map(property => escape(property.name)).join(","),
      ...visibleRows.map(row => properties.map(property => escape(valueText(row, property))).join(",")),
    ].join("\r\n");
    const blob = new Blob([csv], { type: "text/csv;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement("a");
    anchor.href = url;
    anchor.download = (selectedDatabase?.title || "database").replace(/[^a-z0-9-_ ]/gi, "").trim().replace(/\s+/g, "-") + ".csv";
    anchor.click();
    URL.revokeObjectURL(url);
  }

  function updateSelectOptions(property: Property, raw: string) {
    properties = properties.map(item => item.id === property.id
      ? { ...item, options: raw.split(",").map(value => value.trim()).filter(Boolean) }
      : item);
  }

  function updateFormula(property: Property, formula: string) {
    properties = properties.map(item => item.id === property.id ? { ...item, formula } : item);
  }
</script>

<section class="workspace-database-shell">
  {#if loading}
    <div class="workspace-db-empty">Loading local databases...</div>
  {:else if selectedDatabase === null}
    <header class="workspace-db-header">
      <div>
        <p class="workspace-eyebrow">LOCAL COLLECTIONS</p>
        <h2>Databases</h2>
        <p>Create structured collections with typed properties and saved views.</p>
      </div>
      <form class="workspace-db-create" onsubmit={(event) => { event.preventDefault(); void makeDatabase(); }}>
        <input bind:value={newDatabaseTitle} maxlength="120" placeholder="New database name" required />
        <button class="workspace-primary-button" type="submit" disabled={busy || !newDatabaseTitle.trim()}>
          <Plus size={16} /> Create
        </button>
      </form>
    </header>

    {#if databases.length === 0}
      <div class="workspace-db-empty">No databases yet. Create one to start organizing structured data.</div>
    {:else}
      <div class="workspace-db-cards">
        {#each databases as database (database.id)}
          <button class="workspace-db-card" type="button" onclick={() => openDatabase(database)}>
            <Database size={22} />
            <strong>{database.title}</strong>
            <span>{database.description || "Local database"}</span>
            <small>Open collection <ChevronDown size={12} /></small>
          </button>
        {/each}
      </div>
    {/if}
  {:else}
    <header class="workspace-db-header workspace-db-detail-header">
      <div>
        <button class="workspace-db-back" type="button" onclick={() => { selectedDatabase = null; void refreshDatabases(); }}>
          <ArrowLeft size={15} /> All databases
        </button>
        <h2>{selectedDatabase.title}</h2>
        <p>{rows.length} rows · {properties.length} properties · stored locally</p>
      </div>
      <div class="workspace-db-header-actions">
        <button class="workspace-secondary-button" type="button" onclick={exportCsv}>
          <FileDown size={15} /> CSV
        </button>
        <button class="workspace-secondary-button" type="button" onclick={archiveSelectedDatabase}>
          <Archive size={15} /> Archive
        </button>
      </div>
    </header>

    <section class="workspace-db-properties">
      <header>
        <h3>Properties</h3>
        <button type="button" class="workspace-secondary-button" onclick={saveSchema} disabled={busy}>
          <Save size={14} /> Save schema
        </button>
      </header>
      {#each properties as property (property.id)}
        <div class="workspace-db-property">
          <div class="workspace-db-property-heading">
            <strong>{property.name}</strong>
            <span>{property.type}</span>
            <button type="button" class="workspace-icon-button workspace-danger-button" onclick={() => removeProperty(property.id)} aria-label="Remove property">
              <Trash2 size={14} />
            </button>
          </div>
          {#if property.type === "select"}
            <label>
              <span>Options (comma separated)</span>
              <input value={(property.options || []).join(", ")} onblur={(event) => { updateSelectOptions(property, event.currentTarget.value); void saveSchema(); }} />
            </label>
          {:else if property.type === "formula"}
            <label>
              <span>Formula</span>
              <input value={property.formula || ""} onblur={(event) => { updateFormula(property, event.currentTarget.value); void saveSchema(); }} placeholder='e.g. if(prop("priority") > 2, "High", "Normal")' />
            </label>
          {/if}
        </div>
      {/each}

      <form class="workspace-db-property-add" onsubmit={(event) => { event.preventDefault(); void addProperty(); }}>
        <input bind:value={newPropertyName} maxlength="64" placeholder="Property name" required />
        <select bind:value={newPropertyType}>
          <option value="text">Text</option>
          <option value="number">Number</option>
          <option value="checkbox">Checkbox</option>
          <option value="date">Date</option>
          <option value="select">Select</option>
          <option value="formula">Formula</option>
        </select>
        <button class="workspace-primary-button" type="submit"><Plus size={15} /> Add property</button>
      </form>
      {#if formulaErrors.length > 0}
        <p class="workspace-db-warning">{formulaErrors.join(" · ")}</p>
      {/if}
    </section>

    <nav class="workspace-db-views" aria-label="Database view">
      <button class:active={activeView === "table"} aria-pressed={activeView === "table"} type="button" onclick={() => setView("table")}>
        <Table2 size={15} /> Table
      </button>
      <button class:active={activeView === "board"} aria-pressed={activeView === "board"} type="button" onclick={() => setView("board")}>
        <LayoutGrid size={15} /> Board
      </button>
      <button class:active={activeView === "list"} aria-pressed={activeView === "list"} type="button" onclick={() => setView("list")}>
        <List size={15} /> List
      </button>
    </nav>

    <label class="workspace-db-search">
      <Search size={15} />
      <input bind:value={search} placeholder="Search rows" />
    </label>

    {#if activeView === "table"}
      <div class="workspace-db-table-wrap">
        <table class="workspace-db-table">
          <thead>
            <tr>
              {#each properties as property (property.id)}
                <th>{property.name}</th>
              {/each}
              <th></th>
            </tr>
          </thead>
          <tbody>
            {#each visibleRows as row (row.id)}
              <tr>
                {#each properties as property (property.id)}
                  <td>
                    {#if property.type === "formula"}
                      <output>{valueText(row, property)}</output>
                    {:else if property.type === "checkbox"}
                      <input type="checkbox" checked={Boolean(valuesForRow(row)[property.id])} onchange={(event) => { setPendingValue(row.id, property.id, event.currentTarget.checked); void commitRow(row.id); }} />
                    {:else if property.type === "select"}
                      <select value={String(valuesForRow(row)[property.id] ?? "")} onchange={(event) => { setPendingValue(row.id, property.id, event.currentTarget.value); void commitRow(row.id); }}>
                        {#each property.options || [] as option}<option value={option}>{option}</option>{/each}
                      </select>
                    {:else}
                      <input
                        type={property.type === "number" ? "number" : property.type === "date" ? "date" : "text"}
                        value={valueText(row, property)}
                        onchange={(event) => {
                          const raw = event.currentTarget.value;
                          setPendingValue(row.id, property.id, property.type === "number" ? (raw === "" ? null : Number(raw)) : raw);
                          void commitRow(row.id);
                        }}
                      />
                    {/if}
                  </td>
                {/each}
                <td>
                  <button type="button" class="workspace-icon-button workspace-danger-button" onclick={() => removeRow(row.id)} aria-label="Delete row">
                    <Trash2 size={13} />
                  </button>
                </td>
              </tr>
            {/each}
          </tbody>
        </table>
      </div>
    {:else if activeView === "board"}
      {#if !boardProperty}
        <p class="workspace-db-empty">Add a text or select property to group this board.</p>
      {:else}
        <div class="workspace-db-board">
          {#each boardGroups as group (group.name)}
            <section class="workspace-db-board-column">
              <header><strong>{group.name}</strong><span>{group.rows.length}</span></header>
              {#each group.rows as row (row.id)}
                <article>
                  {#each properties.slice(0, 3) as property (property.id)}
                    <span>{property.name}: {valueText(row, property)}</span>
                  {/each}
                </article>
              {/each}
            </section>
          {/each}
        </div>
      {/if}
    {:else}
      <div class="workspace-db-list">
        {#each visibleRows as row (row.id)}
          <article>
            <strong>{String(valuesForRow(row)[properties[0]?.id] ?? "Untitled")}</strong>
            {#each properties.slice(1) as property (property.id)}
              <span>{property.name}: {valueText(row, property)}</span>
            {/each}
          </article>
        {/each}
      </div>
    {/if}

    <button class="workspace-primary-button workspace-db-add-row" type="button" onclick={addRow}>
      <Plus size={16} /> Add row
    </button>
  {/if}

  {#if message}<p class="workspace-status" role="status">{message}</p>{/if}
  {#if error}<p class="workspace-error" role="alert">{error}</p>{/if}
</section>
