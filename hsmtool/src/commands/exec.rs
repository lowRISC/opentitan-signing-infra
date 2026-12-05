// Copyright lowRISC contributors (OpenTitan project).
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

use anyhow::Result;
use cryptoki::session::Session;
use serde::{Deserialize, Serialize};
use serde_annotate::Document;
use std::any::Any;
use std::path::{Path, PathBuf};
use thiserror::Error;

use crate::commands::{update_path_if_relative, BasicResult, Dispatch};
use crate::module::Module;

#[derive(clap::Args, Debug, Serialize, Deserialize)]
pub struct Exec {
    file: PathBuf,
}

#[derive(Serialize)]
pub struct ExecResult {
    pub command: String,
    pub result: Box<dyn erased_serde::Serialize>,
}

#[derive(Debug, Error)]
#[error("Error executing command list: {error:?}")]
pub struct ExecError {
    pub error: anyhow::Error,
    pub result: Document,
}

#[typetag::serde(name = "__exec__")]
impl Dispatch for Exec {
    fn run(
        &self,
        context: &dyn Any,
        hsm: &Module,
        session: Option<&Session>,
    ) -> Result<Box<dyn erased_serde::Serialize>> {
        let commands = std::fs::read_to_string(&self.file)?;
        let commands = serde_annotate::from_str::<Vec<Box<dyn Dispatch>>>(&commands)?;
        let json_file_path = self.file
            .parent()
            .unwrap_or_else(|| Path::new("."));

        // Execute all of the commands, stopping if an error is encountered.
        let mut status = Vec::<ExecResult>::new();
        for mut command in commands {
            let name = command.typetag_name().to_string();
            log::info!("Executing command {name}");

            // Update any filenames from the JSON to be relative to the JSON file
            // unless they are provided as absolute in the file itself.
            command.update_paths(json_file_path);

            match command.run(context, hsm, session) {
                Ok(r) => status.push(ExecResult {
                    command: name,
                    result: r,
                }),
                Err(e) => {
                    status.push(ExecResult {
                        command: name,
                        result: BasicResult::from_error(&e),
                    });
                    return Err(ExecError {
                        error: e,
                        result: serde_annotate::serialize(&status)?,
                    }
                    .into());
                }
            }
        }
        Ok(Box::new(status))
    }

    // Since any command can be supplied in a JSON file it is presumably possible to
    // also supply an exec command. This would effectively recurse into Dispatch::run()
    // for the new JSON file.  Therefore it would be necessary to also resolve the JSON
    // file parameter specified in the first JSON file to the full path relative to the
    // first file. This seems an edge case, but it would appear to be legal based on the
    // way this tool is designed to work.
    fn update_paths(&mut self, json_path: &Path) {
        update_path_if_relative(&mut self.file, json_path);
    }
}
