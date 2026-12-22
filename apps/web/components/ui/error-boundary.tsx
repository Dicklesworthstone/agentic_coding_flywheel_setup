"use client";

import { AlertTriangle, RefreshCw } from "lucide-react";
import Link from "next/link";
import * as React from "react";
import { Button } from "./button";

interface ErrorBoundaryState {
  hasError: boolean;
  error: Error | null;
}

interface ErrorBoundaryProps {
  children: React.ReactNode;
  /** Custom fallback component to show on error */
  fallback?: React.ReactNode;
  /** Called when an error is caught */
  onError?: (error: Error, errorInfo: React.ErrorInfo) => void;
  /** Link to navigate to on "Go Back" action */
  backLink?: string;
  /** Label for the back link */
  backLinkLabel?: string;
}

/**
 * Error boundary component that catches JavaScript errors in child components.
 *
 * React error boundaries must be class components - they cannot be implemented
 * as function components as of React 18.
 *
 * @example
 * ```tsx
 * <ErrorBoundary
 *   backLink="/learn"
 *   backLinkLabel="Learning Hub"
 *   onError={(error) => console.error(error)}
 * >
 *   <LessonContent lesson={lesson} />
 * </ErrorBoundary>
 * ```
 */
export class ErrorBoundary extends React.Component<ErrorBoundaryProps, ErrorBoundaryState> {
  constructor(props: ErrorBoundaryProps) {
    super(props);
    this.state = { hasError: false, error: null };
  }

  static getDerivedStateFromError(error: Error): ErrorBoundaryState {
    return { hasError: true, error };
  }

  componentDidCatch(error: Error, errorInfo: React.ErrorInfo): void {
    // Log error for debugging
    console.error("ErrorBoundary caught an error:", error, errorInfo);

    // Call optional error handler
    this.props.onError?.(error, errorInfo);
  }

  handleRetry = (): void => {
    this.setState({ hasError: false, error: null });
  };

  render(): React.ReactNode {
    if (this.state.hasError) {
      // Custom fallback takes precedence
      if (this.props.fallback) {
        return this.props.fallback;
      }

      const { backLink = "/learn", backLinkLabel = "Learning Hub" } = this.props;

      // Default styled error UI
      return (
        <div className="flex min-h-[400px] items-center justify-center px-5 py-12">
          <div className="w-full max-w-lg text-foreground">
            <AlertTriangle className="size-6 text-destructive" aria-hidden="true" />
            <h2 className="mt-4 font-mono text-2xl font-bold tracking-tight">
              Something went wrong
            </h2>
            <p className="mt-3 text-muted-foreground">
              This part of the page failed to load. It may be temporary, so trying again is worth
              it.
            </p>

            {/* Error details (development only) */}
            {process.env.NODE_ENV === "development" && this.state.error && (
              <div className="mt-6 rounded-lg border border-border bg-card p-4">
                <p className="text-sm font-semibold">Error details</p>
                <pre className="mt-2 overflow-auto text-xs text-muted-foreground">
                  {this.state.error.message}
                </pre>
              </div>
            )}

            <div className="mt-6 flex flex-col gap-3 sm:flex-row">
              <Button onClick={this.handleRetry}>
                <RefreshCw className="h-4 w-4" aria-hidden="true" />
                Try Again
              </Button>
              <Button asChild variant="outline">
                <Link href={backLink}>Go to {backLinkLabel}</Link>
              </Button>
            </div>
          </div>
        </div>
      );
    }

    return this.props.children;
  }
}
