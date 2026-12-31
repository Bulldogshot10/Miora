<script lang="ts">
  import {
    BookOpen, Check, FilePlus2, FileText, Plus, Trash2,
  } from "@lucide/svelte";
  import {
    createWorkspaceForm,
    createWorkspaceTemplate,
    deleteWorkspaceForm,
    deleteWorkspaceTemplate,
    listWorkspaceFormSubmissions,
    listWorkspaceForms,
    listWorkspaceTemplates,
    setWorkspaceFormEnabled,
    submitWorkspaceForm,
    type WorkspaceForm,
    type WorkspaceFormSubmission,
    type WorkspaceTemplate,
  } from "$lib/workspace-studio-api";
  import { createWorkspacePage, saveWorkspacePage } from "$lib/workspace-api";

  export let section: "forms" | "templates";
  export let onOpenPage: (id: number) => void | Promise<void>;

  type FormFieldType = "text" | "number" | "date" | "checkbox" | "select";
  type FormField = { id: string; label: string; type: FormFieldType; required: boolean; options?: string[] };
  type TemplateData = { title: string; body: string; icon: string; properties: Record<string, unknown> };

  let forms: WorkspaceForm[] = [];
  let templates: WorkspaceTemplate[] = [];
  let selectedForm: WorkspaceForm | null = null;
  let submissions: WorkspaceFormSubmission[] = [];
  let loading = true;
  let busy = false;
  let error = "";
  let message = "";

  let formTitle = "";
  let formDescription = "";
  let formFields: FormField[] = [];
  let fieldLabel = "";
  let fieldType: FormFieldType = "text";
  let fieldRequired = true;
  let fieldOptions = "";

  let templateName = "";
  let templateDescription = "";
  let templateTitle = "";
  let templateBody = "";
  let templateIcon = "📝";
  let submissionValues: Record<string, unknown> = {};
  let refreshSequence = 0;
  let submissionSequence = 0;

  $: if (section) void refresh();

  async function refresh() {
    const requestId = ++refreshSequence;
    loading = true;
    error = "";
    try {
      if (section === "forms") {
        const nextForms = await listWorkspaceForms();
        if (requestId !== refreshSequence) return;
        forms = nextForms;
        templates = [];
        if (selectedForm) {
          selectedForm = forms.find(item => item.id === selectedForm?.id) ?? null;
          const submissionRequestId = ++submissionSequence;
          const nextSubmissions = selectedForm
            ? await listWorkspaceFormSubmissions(selectedForm.id)
            : [];
          if (requestId === refreshSequence && submissionRequestId === submissionSequence) {
            submissions = nextSubmissions;
          }
        } else {
          submissionSequence += 1;
          submissions = [];
        }
      } else {
        const nextTemplates = await listWorkspaceTemplates();
        if (requestId !== refreshSequence) return;
        templates = nextTemplates;
        forms = [];
        selectedForm = null;
        submissions = [];
        submissionSequence += 1;
      }
    } catch (cause) {
      if (requestId === refreshSequence) {
        error = cause instanceof Error ? cause.message : String(cause);
      }
    } finally {
      if (requestId === refreshSequence) loading = false;
    }
  }

  function addField() {
    const label = fieldLabel.trim();
    if (!label) return;
    const id = label.toLocaleLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "") || "field_" + Date.now();
    if (formFields.some(item => item.id === id)) {
      error = "A field with that name already exists.";
      return;
    }
    const options = [...new Set(fieldOptions.split(",").map(item => item.trim()).filter(Boolean))];
    if (fieldType === "select" && options.length === 0) {
      error = "Add at least one option for this select field.";
      return;
    }
    formFields = [...formFields, {
      id, label, type: fieldType, required: fieldRequired,
      ...(fieldType === "select" ? { options } : {}),
    }];
    fieldLabel = "";
    fieldOptions = "";
    error = "";
  }

  async function createForm() {
    if (!formTitle.trim() || formFields.length === 0 || busy) return;
    busy = true;
    error = "";
    try {
      const schema = JSON.stringify({ fields: formFields });
      const id = await createWorkspaceForm(formTitle.trim(), formDescription.trim(), schema);
      forms = await listWorkspaceForms();
      selectedForm = forms.find(form => form.id === id) ?? null;
      submissions = [];
      formTitle = "";
      formDescription = "";
      formFields = [];
      message = "Form saved locally.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  async function openForm(form: WorkspaceForm) {
    const requestId = ++submissionSequence;
    selectedForm = form;
    submissionValues = {};
    submissions = [];
    error = "";
    try {
      const value = await listWorkspaceFormSubmissions(form.id);
      if (requestId === submissionSequence && selectedForm?.id === form.id) {
        submissions = value;
      }
    } catch (cause) {
      if (requestId === submissionSequence && selectedForm?.id === form.id) {
        error = cause instanceof Error ? cause.message : String(cause);
      }
    }
  }

  function fieldsForForm(form: WorkspaceForm): FormField[] {
    try {
      const value = JSON.parse(form.schemaJson) as { fields?: FormField[] };
      return Array.isArray(value.fields) ? value.fields : [];
    } catch {
      return [];
    }
  }

  async function saveSubmission() {
    if (!selectedForm || busy) return;
    busy = true;
    error = "";
    try {
      const fields = fieldsForForm(selectedForm);
      for (const field of fields) {
        const value = submissionValues[field.id];
        if (field.required && (value === undefined || value === null || value === "")) {
          throw new Error(field.label + " is required.");
        }
      }
      await submitWorkspaceForm(selectedForm.id, JSON.stringify(submissionValues));
      submissions = await listWorkspaceFormSubmissions(selectedForm.id);
      submissionValues = {};
      message = "Submission saved locally.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  async function toggleForm(form: WorkspaceForm) {
    try {
      await setWorkspaceFormEnabled(form.id, !form.isEnabled);
      forms = await listWorkspaceForms();
      if (selectedForm?.id === form.id) selectedForm = forms.find(item => item.id === form.id) ?? null;
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function removeForm(form: WorkspaceForm) {
    if (!window.confirm("Delete this form and all its submissions?")) return;
    try {
      await deleteWorkspaceForm(form.id);
      if (selectedForm?.id === form.id) {
        selectedForm = null;
        submissions = [];
      }
      forms = await listWorkspaceForms();
      message = "Form deleted.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function createTemplate() {
    if (!templateName.trim() || !templateTitle.trim() || busy) return;
    busy = true;
    error = "";
    try {
      const data: TemplateData = {
        title: templateTitle.trim(),
        body: templateBody,
        icon: templateIcon,
        properties: {},
      };
      await createWorkspaceTemplate(
        templateName.trim(),
        templateDescription.trim(),
        JSON.stringify(data),
      );
      templates = await listWorkspaceTemplates();
      templateName = "";
      templateDescription = "";
      templateTitle = "";
      templateBody = "";
      templateIcon = "📝";
      message = "Template saved locally.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  async function useTemplate(template: WorkspaceTemplate) {
    if (busy) return;
    busy = true;
    error = "";
    try {
      const data = JSON.parse(template.templateJson) as TemplateData;
      const id = await createWorkspacePage(data.title || template.name);
      await saveWorkspacePage(
        id,
        data.title || template.name,
        data.icon || "📄",
        JSON.stringify({ type: "doc", content: [{ type: "paragraph", content: data.body ? [{ type: "text", text: data.body }] : [] }] }),
        JSON.stringify(data.properties || {}),
      );
      await onOpenPage(id);
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  async function removeTemplate(template: WorkspaceTemplate) {
    try {
      await deleteWorkspaceTemplate(template.id);
      templates = templates.filter(item => item.id !== template.id);
      message = "Template deleted.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  function prettyDate(value: string): string {
    const date = new Date(value);
    return Number.isFinite(date.getTime()) ? date.toLocaleString([], { dateStyle: "medium", timeStyle: "short" }) : value;
  }
</script>

<section class="workspace-studio-shell">
  <header class="workspace-studio-header">
    <div>
      <p class="workspace-eyebrow">LOCAL WORKSPACE</p>
      <h2>{section === "forms" ? "Forms" : "Templates"}</h2>
      <p>
        {#if section === "forms"}
          Build local forms and keep every response in the encrypted workspace database.
        {:else}
          Save reusable page starters and create notes from them.
        {/if}
      </p>
    </div>
  </header>

  {#if loading}
    <div class="workspace-db-empty">Loading local workspace tools...</div>
  {:else if section === "forms"}
    <div class="workspace-studio-grid">
      <form class="workspace-studio-form" onsubmit={(event) => { event.preventDefault(); void createForm(); }}>
        <h3><FileText size={17} /> New form</h3>
        <label><span>Form title</span><input bind:value={formTitle} maxlength="120" required placeholder="Daily reflection" /></label>
        <label><span>Description</span><textarea bind:value={formDescription} rows="2" maxlength="1000" placeholder="What is this form for?"></textarea></label>
        <div class="workspace-studio-divider"></div>
        <strong class="workspace-studio-subtitle">Fields</strong>
        {#each formFields as field (field.id)}
          <div class="workspace-studio-field-preview">
            <span>{field.label}</span><small>{field.type}{field.required ? " · required" : ""}</small>
            <button type="button" class="workspace-icon-button workspace-danger-button" onclick={() => formFields = formFields.filter(item => item.id !== field.id)} aria-label="Remove field"><Trash2 size={12} /></button>
          </div>
        {/each}
        <label><span>Field label</span><input bind:value={fieldLabel} maxlength="80" placeholder="Question" /></label>
        <label><span>Field type</span>
          <select bind:value={fieldType}>
            <option value="text">Text</option><option value="number">Number</option><option value="date">Date</option><option value="checkbox">Checkbox</option><option value="select">Select</option>
          </select>
        </label>
        {#if fieldType === "select"}
          <label><span>Options (comma separated)</span><input bind:value={fieldOptions} placeholder="Option A, Option B" /></label>
        {/if}
        <label class="workspace-studio-checkbox"><input type="checkbox" bind:checked={fieldRequired} /> Required</label>
        <button class="workspace-secondary-button" type="button" onclick={addField} disabled={!fieldLabel.trim()}><Plus size={14} /> Add field</button>
        <button class="workspace-primary-button" type="submit" disabled={busy || !formTitle.trim() || formFields.length === 0}><Check size={14} /> Save form</button>
      </form>

      <div class="workspace-studio-list">
        <h3>Your forms</h3>
        {#if forms.length === 0}
          <div class="workspace-db-empty">No forms yet. Build your first local form.</div>
        {:else}
          {#each forms as form (form.id)}
            <article class:active={selectedForm?.id === form.id} class="workspace-studio-item">
              <button type="button" class="workspace-studio-open" onclick={() => openForm(form)}>
                <strong>{form.title}</strong><small>{fieldsForForm(form).length} fields · {form.isEnabled ? "Enabled" : "Disabled"}</small>
              </button>
              <button type="button" class="workspace-secondary-button" onclick={() => toggleForm(form)}>{form.isEnabled ? "Pause" : "Enable"}</button>
              <button type="button" class="workspace-icon-button workspace-danger-button" onclick={() => removeForm(form)} aria-label="Delete form"><Trash2 size={13} /></button>
            </article>
          {/each}
        {/if}

        {#if selectedForm}
          <form class="workspace-studio-submit" onsubmit={(event) => { event.preventDefault(); void saveSubmission(); }}>
            <h3>{selectedForm.title}</h3>
            <p>{selectedForm.description}</p>
            {#each fieldsForForm(selectedForm) as field (field.id)}
              <label>
                <span>{field.label}{field.required ? " *" : ""}</span>
                {#if field.type === "checkbox"}
                  <input type="checkbox" checked={Boolean(submissionValues[field.id])} onchange={(event) => { submissionValues = { ...submissionValues, [field.id]: event.currentTarget.checked }; }} />
                {:else if field.type === "select"}
                  <select bind:value={submissionValues[field.id]}>
                    <option value="">Choose...</option>
                    {#each field.options || [] as option}<option value={option}>{option}</option>{/each}
                  </select>
                {:else}
                  <input type={field.type === "number" ? "number" : field.type === "date" ? "date" : "text"} bind:value={submissionValues[field.id]} />
                {/if}
              </label>
            {/each}
            <button class="workspace-primary-button" type="submit" disabled={busy || !selectedForm.isEnabled}>Save response</button>
          </form>
          <div class="workspace-studio-submissions">
            <strong>Responses ({submissions.length})</strong>
            {#each submissions as submission (submission.id)}
              <article><small>{prettyDate(submission.createdAt)}</small><code>{submission.valuesJson}</code></article>
            {/each}
          </div>
        {/if}
      </div>
    </div>
  {:else}
    <div class="workspace-studio-grid">
      <form class="workspace-studio-form" onsubmit={(event) => { event.preventDefault(); void createTemplate(); }}>
        <h3><BookOpen size={17} /> New page template</h3>
        <label><span>Template name</span><input bind:value={templateName} required maxlength="120" placeholder="Weekly review" /></label>
        <label><span>Description</span><input bind:value={templateDescription} maxlength="1000" placeholder="Reusable weekly planning page" /></label>
        <label><span>Page title</span><input bind:value={templateTitle} required maxlength="160" placeholder="Weekly review" /></label>
        <label><span>Icon</span><input bind:value={templateIcon} maxlength="8" /></label>
        <label><span>Starter content</span><textarea bind:value={templateBody} rows="8" placeholder="# Priorities&#10;&#10;## Notes&#10;&#10;## Next actions"></textarea></label>
        <button class="workspace-primary-button" type="submit" disabled={busy || !templateName.trim() || !templateTitle.trim()}><Plus size={14} /> Save template</button>
      </form>
      <div class="workspace-studio-list">
        <h3>Saved templates</h3>
        {#if templates.length === 0}
          <div class="workspace-db-empty">No templates yet. Create a starter page and reuse it.</div>
        {:else}
          {#each templates as template (template.id)}
            <article class="workspace-studio-item">
              <div class="workspace-studio-open">
                <strong>{template.name}</strong><small>{template.description || "Page template"}</small>
              </div>
              <button type="button" class="workspace-primary-button" onclick={() => useTemplate(template)}><FilePlus2 size={14} /> Use</button>
              <button type="button" class="workspace-icon-button workspace-danger-button" onclick={() => removeTemplate(template)} aria-label="Delete template"><Trash2 size={13} /></button>
            </article>
          {/each}
        {/if}
      </div>
    </div>
  {/if}

  {#if message}<p class="workspace-status" role="status">{message}</p>{/if}
  {#if error}<p class="workspace-error" role="alert">{error}</p>{/if}
</section>
