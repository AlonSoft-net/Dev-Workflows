//! The B4 probe's shared YAML model, copied from probe/yaml/rust-shared: the neutral node tree a library's lowest
//! layer fills, the engine's subset checks, its typed model and binding, and the entry point that prints one line
//! for each file. Every error names the file, the line, the column and the property's path. The B4 probe's counting
//! allocator, bench and edit workloads stay there: a global allocator here would count every mode's allocations.

use std::collections::{HashMap, HashSet};
use std::fmt;
use std::path::Path;
/// The kind of a node the library's parser reported.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Kind {
    Scalar,
    Mapping,
    Sequence,
    Alias,
}

/// One node of a configuration file as a library's lowest layer reports it.
#[derive(Debug)]
pub struct Node {
    pub kind: Kind,
    pub value: String,
    pub plain: bool,
    pub line: usize,
    pub column: usize,
    pub anchor: Option<String>,
    pub tag: Option<String>,
    pub flow: bool,
    pub items: Vec<Node>,
    pub entries: Vec<(Node, Node)>,
}

impl Node {
    pub fn new(kind: Kind, line: usize, column: usize) -> Node {
        Node { kind, value: String::new(), plain: false, line, column, anchor: None, tag: None, flow: false, items: Vec::new(), entries: Vec::new() }
    }
}

/// A file's stream: its documents, and the directives written before them.
#[derive(Default, Debug)]
pub struct Stream {
    pub documents: Vec<Node>,
    pub directives: usize,
}

/// The neutral events a library's parser gives, in its order.
pub enum EventKind {
    Scalar { value: String, plain: bool },
    Alias,
    MappingStart,
    SequenceStart,
    End,
}

/// Builds the node tree from a library's events, translated into the neutral ones.
#[derive(Default)]
pub struct TreeBuilder {
    open: Vec<(Node, Option<Node>)>,
    pub stream: Stream,
}

impl TreeBuilder {
    pub fn add(&mut self, kind: EventKind, line: usize, column: usize, anchor: Option<String>, tag: Option<String>, flow: bool) {
        let node = match kind {
            EventKind::End => {
                let (node, _) = self.open.pop().expect("an end without a start");
                self.attach(node);
                return;
            }
            EventKind::Scalar { value, plain } => Node { value, plain, anchor, tag, ..Node::new(Kind::Scalar, line, column) },
            EventKind::Alias => Node::new(Kind::Alias, line, column),
            EventKind::MappingStart => Node { anchor, tag, flow, ..Node::new(Kind::Mapping, line, column) },
            EventKind::SequenceStart => Node { anchor, tag, flow, ..Node::new(Kind::Sequence, line, column) },
        };
        if matches!(node.kind, Kind::Mapping | Kind::Sequence) {
            self.open.push((node, None));
        } else {
            self.attach(node);
        }
    }

    fn attach(&mut self, node: Node) {
        let Some((parent, pending_key)) = self.open.last_mut() else {
            self.stream.documents.push(node);
            return;
        };
        if parent.kind == Kind::Sequence {
            parent.items.push(node);
        } else if let Some(key) = pending_key.take() {
            parent.entries.push((key, node));
        } else {
            *pending_key = Some(node);
        }
    }
}

/// A configuration error: where it is and what was wrong.
#[derive(Debug)]
pub struct ConfigurationError(pub String);

impl fmt::Display for ConfigurationError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str(&self.0)
    }
}

pub const MAX_DEPTH: usize = 32;
pub const MAX_SCALAR_LENGTH: usize = 64 * 1024;

/// A map that keeps its keys' insertion order, as .NET's Dictionary does while nothing is removed.
pub struct Ordered<T> {
    keys: Vec<String>,
    values: HashMap<String, T>,
}

impl<T> Default for Ordered<T> {
    fn default() -> Self {
        Ordered { keys: Vec::new(), values: HashMap::new() }
    }
}

impl<T> Ordered<T> {
    pub fn insert(&mut self, key: String, value: T) {
        if !self.values.contains_key(&key) {
            self.keys.push(key.clone());
        }
        self.values.insert(key, value);
    }
    pub fn contains(&self, key: &str) -> bool {
        self.values.contains_key(key)
    }
    pub fn len(&self) -> usize {
        self.keys.len()
    }
    pub fn is_empty(&self) -> bool {
        self.keys.is_empty()
    }
    pub fn iter(&self) -> impl Iterator<Item = (&String, &T)> {
        self.keys.iter().map(|key| (key, &self.values[key]))
    }
}

#[derive(Default)]
pub struct Configuration {
    pub schema_version: i32,
    pub project_name: String,
    pub engine_version: String,
    pub hosts: HashMap<String, HostSettings>,
    pub groups: HashMap<String, Ordered<Step>>,
    pub workflows: Ordered<Workflow>,
    pub policies: PolicySettings,
}

#[derive(Default)]
pub struct HostSettings {
    pub provider: String,
    pub repository: Option<String>,
}

#[derive(Default)]
pub struct Workflow {
    pub extends: Option<String>,
    pub description: Option<String>,
    pub hooks: Hooks,
    pub steps: Ordered<Step>,
}

#[derive(Default)]
pub struct Hooks {
    pub before: Vec<String>,
    pub on_failure: Vec<String>,
    pub finally: Vec<String>,
}

impl Hooks {
    pub fn count(&self) -> usize {
        self.before.len() + self.on_failure.len() + self.finally.len()
    }
}

#[derive(Default)]
pub struct Step {
    pub uses: Option<String>,
    pub needs: Vec<String>,
    pub before: Option<String>,
    pub enabled: Option<bool>,
    pub with: HashMap<String, Value>,
    pub when: Option<Condition>,
    pub hooks: Hooks,
}

pub struct Condition {
    pub operator: String,
    pub fact: Option<String>,
    pub operands: Vec<Condition>,
}

#[derive(Default)]
pub struct PolicySettings {
    pub protected_branch: Option<String>,
    pub destinations: HashMap<String, Policy>,
}

#[derive(Default)]
pub struct Policy {
    pub approvals: Vec<(String, i32)>,
    pub distinct_approvers: bool,
    pub requires: Vec<String>,
}

/// A scalar as the engine's own rules resolve it.
#[derive(Debug, PartialEq)]
pub enum Value {
    Null,
    Boolean(bool),
    Integer(i64),
    Text(String),
}

type Outcome<T> = Result<T, ConfigurationError>;

/// Rejects what the subset excludes, then binds and validates.
pub struct Reader<'a> {
    pub file: &'a str,
}

impl Reader<'_> {
    fn fail(&self, line: usize, column: usize, path: &str, message: &str) -> ConfigurationError {
        let prefix = if path.is_empty() { String::new() } else { format!("{path}: ") };
        ConfigurationError(format!("{}:{line}:{column}: {prefix}{message}", self.file))
    }

    fn fail_at(&self, node: &Node, path: &str, message: &str) -> ConfigurationError {
        self.fail(node.line, node.column, path, message)
    }

    fn unknown(&self, node: &Node, path: &str) -> ConfigurationError {
        self.fail_at(node, path, "the property is unknown")
    }

    pub fn read(&self, stream: &Stream) -> Outcome<Configuration> {
        if stream.directives > 0 {
            return Err(self.fail(1, 1, "", "a directive is outside the subset"));
        }
        if stream.documents.len() != 1 {
            return Err(self.fail(1, 1, "", &format!("the file holds {} documents, and the subset takes exactly one", stream.documents.len())));
        }
        let root = &stream.documents[0];
        self.check_subset(root, "", 1)?;
        let mut c = Configuration::default();
        for (key, value, path) in self.entries(root, "")? {
            match key {
                "schemaVersion" => c.schema_version = self.integer(value, &path)?,
                "project" => {
                    for (k, v, p) in self.entries(value, &path)? {
                        if k == "name" { c.project_name = self.text(v, &p)? } else { return Err(self.unknown(v, &p)) }
                    }
                }
                "engine" => {
                    for (k, v, p) in self.entries(value, &path)? {
                        if k == "version" { c.engine_version = self.text(v, &p)? } else { return Err(self.unknown(v, &p)) }
                    }
                }
                "hosts" => {
                    for (name, host_node, host_path) in self.entries(value, &path)? {
                        let mut host = HostSettings::default();
                        for (k, v, p) in self.entries(host_node, &host_path)? {
                            match k {
                                "provider" => host.provider = self.text(v, &p)?,
                                "repository" => host.repository = Some(self.text(v, &p)?),
                                _ => return Err(self.unknown(v, &p)),
                            }
                        }
                        c.hosts.insert(name.to_string(), host);
                    }
                }
                "groups" => {
                    for (name, group_node, group_path) in self.entries(value, &path)? {
                        let mut steps = Ordered::default();
                        for (k, v, p) in self.entries(group_node, &group_path)? {
                            if k == "steps" { self.bind_steps(v, &p, &mut steps)? } else { return Err(self.unknown(v, &p)) }
                        }
                        c.groups.insert(name.to_string(), steps);
                    }
                }
                "workflows" => {
                    for (name, workflow_node, workflow_path) in self.entries(value, &path)? {
                        let workflow = self.bind_workflow(workflow_node, &workflow_path)?;
                        c.workflows.insert(name.to_string(), workflow);
                    }
                }
                "policies" => {
                    for (k, v, p) in self.entries(value, &path)? {
                        if k == "source" {
                            for (sk, sv, sp) in self.entries(v, &p)? {
                                if sk == "protectedBranch" { c.policies.protected_branch = Some(self.text(sv, &sp)?) } else { return Err(self.unknown(sv, &sp)) }
                            }
                        } else {
                            let policy = self.bind_policy(v, &p)?;
                            c.policies.destinations.insert(k.to_string(), policy);
                        }
                    }
                }
                _ => return Err(self.unknown(value, &path)),
            }
        }
        self.validate(&c, root)?;
        Ok(c)
    }

    fn check_subset(&self, node: &Node, path: &str, depth: usize) -> Outcome<()> {
        if depth > MAX_DEPTH {
            return Err(self.fail_at(node, path, &format!("the nesting is deeper than {MAX_DEPTH}")));
        }
        if node.kind == Kind::Alias {
            return Err(self.fail_at(node, path, "an alias is outside the subset"));
        }
        if node.anchor.is_some() {
            return Err(self.fail_at(node, path, "an anchor is outside the subset"));
        }
        if node.tag.is_some() {
            return Err(self.fail_at(node, path, "a tag is outside the subset"));
        }
        match node.kind {
            Kind::Scalar => {
                if node.value.chars().count() > MAX_SCALAR_LENGTH {
                    return Err(self.fail_at(node, path, &format!("a scalar is longer than {MAX_SCALAR_LENGTH} characters")));
                }
            }
            Kind::Mapping => {
                if node.flow {
                    return Err(self.fail_at(node, path, "a flow mapping is outside the subset"));
                }
                let mut seen = HashSet::with_capacity(node.entries.len());
                for (key, value) in &node.entries {
                    if key.kind != Kind::Scalar || key.anchor.is_some() || key.tag.is_some() {
                        return Err(self.fail_at(key, path, "a key must be a scalar"));
                    }
                    if key.plain && key.value == "<<" {
                        return Err(self.fail_at(key, path, "a merge key is outside the subset"));
                    }
                    let child_path = join(path, &key.value);
                    if !seen.insert(key.value.as_str()) {
                        return Err(self.fail_at(key, &child_path, "the key is repeated"));
                    }
                    self.check_subset(value, &child_path, depth + 1)?;
                }
            }
            Kind::Sequence => {
                for (index, item) in node.items.iter().enumerate() {
                    let item_path = format!("{path}[{index}]");
                    if node.flow && item.kind != Kind::Scalar {
                        return Err(self.fail_at(item, &item_path, "a flow sequence holds scalars alone"));
                    }
                    self.check_subset(item, &item_path, depth + 1)?;
                }
            }
            Kind::Alias => {}
        }
        Ok(())
    }

    fn bind_workflow(&self, node: &Node, path: &str) -> Outcome<Workflow> {
        let mut workflow = Workflow::default();
        for (k, v, p) in self.entries(node, path)? {
            match k {
                "extends" => workflow.extends = Some(self.text(v, &p)?),
                "description" => workflow.description = Some(self.text(v, &p)?),
                "hooks" => workflow.hooks = self.bind_hooks(v, &p)?,
                "steps" => self.bind_steps(v, &p, &mut workflow.steps)?,
                _ => return Err(self.unknown(v, &p)),
            }
        }
        Ok(workflow)
    }

    fn bind_steps(&self, node: &Node, path: &str, steps: &mut Ordered<Step>) -> Outcome<()> {
        for (name, step_node, step_path) in self.entries(node, path)? {
            let mut step = Step::default();
            for (k, v, p) in self.entries(step_node, &step_path)? {
                match k {
                    "uses" => step.uses = Some(self.text(v, &p)?),
                    "needs" => step.needs.extend(self.names(v, &p)?),
                    "before" => step.before = Some(self.text(v, &p)?),
                    "enabled" => step.enabled = Some(self.boolean(v, &p)?),
                    "with" => {
                        for (wk, wv, wp) in self.entries(v, &p)? {
                            let resolved = self.resolve(wv, &wp)?;
                            step.with.insert(wk.to_string(), resolved);
                        }
                    }
                    "when" => step.when = Some(self.bind_condition(v, &p)?),
                    "hooks" => step.hooks = self.bind_hooks(v, &p)?,
                    _ => return Err(self.unknown(v, &p)),
                }
            }
            steps.insert(name.to_string(), step);
        }
        Ok(())
    }

    fn bind_hooks(&self, node: &Node, path: &str) -> Outcome<Hooks> {
        let mut hooks = Hooks::default();
        for (k, v, p) in self.entries(node, path)? {
            let list = match k {
                "before" => &mut hooks.before,
                "onFailure" => &mut hooks.on_failure,
                "finally" => &mut hooks.finally,
                _ => return Err(self.unknown(v, &p)),
            };
            for (index, item) in self.sequence(v, &p)?.iter().enumerate() {
                for (hk, hv, hp) in self.entries(item, &format!("{p}[{index}]"))? {
                    if hk == "uses" { list.push(self.text(hv, &hp)?) } else { return Err(self.unknown(hv, &hp)) }
                }
            }
        }
        Ok(hooks)
    }

    fn bind_condition(&self, node: &Node, path: &str) -> Outcome<Condition> {
        if node.kind == Kind::Scalar {
            return Ok(Condition { operator: "fact".into(), fact: Some(self.text(node, path)?), operands: Vec::new() });
        }
        let entries = self.entries(node, path)?;
        if entries.len() != 1 {
            return Err(self.fail_at(node, path, "a condition has exactly one operator"));
        }
        let (op, operand, operand_path) = &entries[0];
        match *op {
            "all" | "any" => {
                let mut operands = Vec::new();
                for (index, item) in self.sequence(operand, operand_path)?.iter().enumerate() {
                    operands.push(self.bind_condition(item, &format!("{operand_path}[{index}]"))?);
                }
                Ok(Condition { operator: op.to_string(), fact: None, operands })
            }
            "not" => Ok(Condition { operator: op.to_string(), fact: None, operands: vec![self.bind_condition(operand, operand_path)?] }),
            _ => Err(self.unknown(operand, operand_path)),
        }
    }

    fn bind_policy(&self, node: &Node, path: &str) -> Outcome<Policy> {
        let mut policy = Policy::default();
        for (k, v, p) in self.entries(node, path)? {
            match k {
                "approvals" => {
                    for (index, item) in self.sequence(v, &p)?.iter().enumerate() {
                        let item_path = format!("{p}[{index}]");
                        let (mut role, mut count) = (None, 1);
                        for (ak, av, ap) in self.entries(item, &item_path)? {
                            match ak {
                                "role" => role = Some(self.text(av, &ap)?),
                                "count" => count = self.integer(av, &ap)?,
                                _ => return Err(self.unknown(av, &ap)),
                            }
                        }
                        let role = role.ok_or_else(|| self.fail_at(item, &item_path, "an approval names its role"))?;
                        policy.approvals.push((role, count));
                    }
                }
                "distinctApprovers" => policy.distinct_approvers = self.boolean(v, &p)?,
                "requires" => policy.requires.extend(self.names(v, &p)?),
                _ => return Err(self.unknown(v, &p)),
            }
        }
        Ok(policy)
    }

    fn validate(&self, c: &Configuration, root: &Node) -> Outcome<()> {
        if c.schema_version != 1 {
            return Err(self.fail_at(root, "schemaVersion", &format!("the schema version is {}, and this engine reads version 1", c.schema_version)));
        }
        if c.project_name.is_empty() {
            return Err(self.fail_at(root, "project.name", "the project names itself"));
        }
        if c.engine_version.is_empty() {
            return Err(self.fail_at(root, "engine.version", "the engine's version is required"));
        }
        for (name, workflow) in c.workflows.iter() {
            for (step_name, step) in workflow.steps.iter() {
                if workflow.extends.is_none() && step.uses.is_none() {
                    return Err(self.fail_at(root, &format!("workflows.{name}.steps.{step_name}"), "a step of a workflow that extends none names what it uses"));
                }
                for need in &step.needs {
                    if workflow.extends.is_none() && !workflow.steps.contains(need) {
                        return Err(self.fail_at(root, &format!("workflows.{name}.steps.{step_name}.needs"), &format!("the step needs '{need}', which the workflow doesn't hold")));
                    }
                }
            }
        }
        Ok(())
    }

    /// The engine's own scalar rules: the YAML 1.2 core schema's null, booleans and decimal integers, for plain
    /// scalars alone. A quoted scalar is always text.
    fn resolve(&self, node: &Node, path: &str) -> Outcome<Value> {
        if node.kind != Kind::Scalar {
            return Err(self.fail_at(node, path, "a value here is a scalar"));
        }
        let text = &node.value;
        if !node.plain {
            return Ok(Value::Text(text.clone()));
        }
        Ok(match text.as_str() {
            "" | "~" | "null" => Value::Null,
            "true" => Value::Boolean(true),
            "false" => Value::Boolean(false),
            _ if is_decimal(text) => Value::Integer(text.parse().expect("decimal digits parse")),
            _ => Value::Text(text.clone()),
        })
    }

    fn text(&self, node: &Node, path: &str) -> Outcome<String> {
        match self.resolve(node, path)? {
            Value::Text(text) => Ok(text),
            Value::Null => Err(self.fail_at(node, path, "a text is required, and the value is null")),
            Value::Boolean(value) => Err(self.fail_at(node, path, &format!("a text is required, and the value is {value}; quote it to make it text"))),
            Value::Integer(value) => Err(self.fail_at(node, path, &format!("a text is required, and the value is {value}; quote it to make it text"))),
        }
    }

    fn integer(&self, node: &Node, path: &str) -> Outcome<i32> {
        match self.resolve(node, path)? {
            Value::Integer(value) if i32::try_from(value).is_ok() => Ok(value as i32),
            _ => Err(self.fail_at(node, path, &format!("an integer is required, and the value is '{}'", node.value))),
        }
    }

    fn boolean(&self, node: &Node, path: &str) -> Outcome<bool> {
        match self.resolve(node, path)? {
            Value::Boolean(value) => Ok(value),
            _ => Err(self.fail_at(node, path, &format!("true or false is required, and the value is '{}'", node.value))),
        }
    }

    fn names(&self, node: &Node, path: &str) -> Outcome<Vec<String>> {
        if node.kind != Kind::Sequence {
            return Ok(vec![self.text(node, path)?]);
        }
        node.items.iter().enumerate().map(|(index, item)| self.text(item, &format!("{path}[{index}]"))).collect()
    }

    fn sequence<'n>(&self, node: &'n Node, path: &str) -> Outcome<&'n [Node]> {
        if node.kind == Kind::Sequence { Ok(&node.items) } else { Err(self.fail_at(node, path, "a sequence is required")) }
    }

    fn entries<'n>(&self, node: &'n Node, path: &str) -> Outcome<Vec<(&'n str, &'n Node, String)>> {
        if node.kind != Kind::Mapping {
            return Err(self.fail_at(node, path, "a mapping is required"));
        }
        Ok(node.entries.iter().map(|(key, value)| (key.value.as_str(), value, join(path, &key.value))).collect())
    }
}

fn is_decimal(text: &str) -> bool {
    let bytes = text.as_bytes();
    let start = usize::from(!bytes.is_empty() && (bytes[0] == b'-' || bytes[0] == b'+'));
    start != bytes.len() && bytes.len() - start <= 18 && bytes[start..].iter().all(u8::is_ascii_digit)
}

fn join(path: &str, key: &str) -> String {
    if path.is_empty() { key.to_string() } else { format!("{path}.{key}") }
}

/// What a library's loader returns: the neutral stream, or the library's own refusal as its type and message.
pub type Loaded = Result<Stream, (String, String)>;

/// The yaml mode: reads each file through the library's loader and binds it, printing one line each. It returns 1
/// where any file failed, and 0 otherwise.
pub fn run(files: &[String], load: fn(&str) -> Loaded) -> i32 {
    let mut failed = false;
    for file in files {
        let name = Path::new(file).file_name().unwrap().to_string_lossy().into_owned();
        let text = match std::fs::read(file).map(String::from_utf8) {
            Ok(Ok(text)) => text,
            other => {
                failed = true;
                println!("error: {name}: the file isn't UTF-8 or doesn't read: {other:?}");
                continue;
            }
        };
        let outcome = match load(&text) {
            Err((kind, message)) => {
                failed = true;
                println!("error: {name}: the library refused it: {kind}: {}", one_line(&message));
                continue;
            }
            Ok(stream) => Reader { file: &name }.read(&stream),
        };
        match outcome {
            Err(error) => {
                failed = true;
                println!("error: {error}");
            }
            Ok(c) => {
                let (mut steps, mut hooks, mut conditions, mut settings) = (0, 0, 0, 0);
                for (_, workflow) in c.workflows.iter() {
                    steps += workflow.steps.len();
                    hooks += workflow.hooks.count();
                    for (_, step) in workflow.steps.iter() {
                        hooks += step.hooks.count();
                        conditions += usize::from(step.when.is_some());
                        settings += step.with.len();
                    }
                }
                println!(
                    "yaml: {name}: project {}, workflows {}, steps {steps}, hooks {hooks}, conditions {conditions}, settings {settings}, groups {}, policies {}",
                    c.project_name,
                    c.workflows.len(),
                    c.groups.len(),
                    c.policies.destinations.len()
                );
            }
        }
    }
    i32::from(failed)
}

fn one_line(text: &str) -> String {
    text.split_whitespace().collect::<Vec<_>>().join(" ")
}
